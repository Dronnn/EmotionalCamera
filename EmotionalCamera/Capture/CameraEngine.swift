//
//  CameraEngine.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Metal
import QuartzCore

/// Owns the capture session, renders every frame and records it.
/// Runs on one serial queue, the same one that delivers the samples.
actor CameraEngine {
    enum Failure: Error {
        case noCamera
        case notRecording
    }

    private nonisolated let queue = DispatchSerialQueue(label: "camera.engine", qos: .userInteractive)
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let renderer: Renderer
    private let masker = SubjectMasker()
    private let session = AVCaptureSession()
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private lazy var delegate = CaptureDelegate(engine: self)
    private var layer: CAMetalLayer?
    private var isConfigured = false

    private var firstFrame: CMTime?
    private var mask: (value: SubjectMask, time: CMTime)?
    private var isMasking = false
    private var generation = 0

    private var recording: MovieWriter?
    private var isFinishing = false
    private var pending: [Int: PendingFrame] = [:]
    private var frameNumber = 0
    private var drained: CheckedContinuation<Void, Never>?

    /// Keeps everything the GPU reads or writes alive until it is done.
    private final class PendingFrame {
        let input: CVReadOnlyPixelBuffer
        let textures: [CVMetalTexture]
        let time: CMTime
        var output: CVMutablePixelBuffer?

        init(input: CVReadOnlyPixelBuffer, textures: [CVMetalTexture], time: CMTime, output: consuming CVMutablePixelBuffer?) {
            self.input = input
            self.textures = textures
            self.time = time
            self.output = consume output
        }
    }

    init() throws {
        renderer = try Renderer()
    }

    // MARK: - Setup

    func attach(_ layer: sending CAMetalLayer) {
        layer.device = renderer.device
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = false
        layer.drawableSize = CGSize(width: Renderer.width, height: Renderer.heightInPixels)
        self.layer = layer
    }

    func setEffects(_ emitters: [Emitter]) throws {
        try renderer.setEmitters(emitters)
    }

    func setTuning(_ tuning: EffectTuning) {
        renderer.tuning = tuning
    }

    func start(_ position: AVCaptureDevice.Position, withMicrophone: Bool) throws {
        #if targetEnvironment(simulator)
        startSimulatedCamera(position)
        #else
        try configure(position, withMicrophone: withMicrophone)
        if !session.isRunning { session.startRunning() }
        #endif
    }

    func stop() {
        session.stopRunning()
        #if targetEnvironment(simulator)
        simulatedCamera = nil
        #endif
    }

    private func configure(_ position: AVCaptureDevice.Position, withMicrophone: Bool) throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else { throw Failure.noCamera }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.automaticallyConfiguresCaptureDeviceForWideColor = false

        for case let input as AVCaptureDeviceInput in session.inputs where input.device.hasMediaType(.video) {
            session.removeInput(input)
        }
        let input = try AVCaptureDeviceInput(device: camera)
        guard session.canAddInput(input) else { throw Failure.noCamera }
        session.addInput(input)

        if !isConfigured {
            videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
            videoOutput.alwaysDiscardsLateVideoFrames = true
            videoOutput.setSampleBufferDelegate(delegate, queue: queue)
            audioOutput.setSampleBufferDelegate(delegate, queue: queue)
            if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
            isConfigured = true
        }
        if withMicrophone, !session.outputs.contains(audioOutput), let microphone = AVCaptureDevice.default(for: .audio) {
            let input = try AVCaptureDeviceInput(device: microphone)
            if session.canAddInput(input), session.canAddOutput(audioOutput) {
                session.addInput(input)
                session.addOutput(audioOutput)
            }
        }

        // Full HD at 60 frames per second, the widest field of view first.
        let formats = camera.formats.filter { format in
            let size = format.formatDescription.dimensions
            return size.width == 1920 && size.height == 1080
                && format.supportedColorSpaces.contains(.sRGB)
                && format.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
        }
        guard let format = formats.max(by: { $0.videoFieldOfView < $1.videoFieldOfView }) else { throw Failure.noCamera }
        try camera.lockForConfiguration()
        camera.activeFormat = format
        camera.activeColorSpace = .sRGB
        camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
        camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60)
        camera.unlockForConfiguration()

        if let connection = videoOutput.connection(with: .video) {
            if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = position == .front
            }
        }
        mask = nil
        generation += 1
    }

    // MARK: - Frames

    func consume(_ frame: CVReadOnlyPixelBuffer, at time: CMTime) {
        updateMask(with: frame, at: time)
        // Three frames on the GPU is the limit; later ones are dropped.
        guard pending.count < 3, !isFinishing else { return }
        do {
            try render(frame, at: time)
        } catch {
            assertionFailure("Frame failed: \(error)")
        }
    }

    func consume(sound: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>, at time: CMTime) {
        guard !isFinishing else { return }
        try? recording?.append(sound, at: time)
    }

    private func render(_ frame: CVReadOnlyPixelBuffer, at time: CMTime) throws {
        let start = firstFrame ?? time
        firstFrame = start
        guard let input = renderer.texture(from: frame), let inputTexture = CVMetalTextureGetTexture(input),
              let commands = renderer.queue.makeCommandBuffer()
        else { return }
        var textures = [input]

        var maskTexture: (any MTLTexture)?
        if let mask, (time - mask.time).seconds < 0.25, let texture = renderer.texture(from: mask.value.buffer) {
            textures.append(texture)
            maskTexture = CVMetalTextureGetTexture(texture)
        }

        let drawable = layer?.nextDrawable()
        var output: CVMutablePixelBuffer?
        var target = drawable?.texture
        if let recording {
            let buffer = try recording.makeBuffer()
            guard let texture = renderer.texture(from: buffer) else { return }
            textures.append(texture)
            target = CVMetalTextureGetTexture(texture)
            output = consume buffer
        }
        guard let target else { return }

        renderer.draw(frame: inputTexture, mask: maskTexture, time: (time - start).seconds, into: target, using: commands)
        if let drawable {
            if target !== drawable.texture, let blit = commands.makeBlitCommandEncoder() {
                blit.copy(from: target, to: drawable.texture)
                blit.endEncoding()
            }
            commands.present(drawable)
        }

        frameNumber += 1
        let number = frameNumber
        if output != nil { recording?.startSessionIfNeeded(at: time) }
        pending[number] = PendingFrame(input: frame, textures: textures, time: time, output: consume output)
        commands.addCompletedHandler { [self] _ in
            queue.async { self.assumeIsolated { $0.complete(number) } }
        }
        commands.commit()
    }

    private func complete(_ number: Int) {
        guard let frame = pending.removeValue(forKey: number) else { return }
        if let output = frame.output.take() {
            try? recording?.append(CVReadOnlyPixelBuffer(output), at: frame.time)
        }
        if pending.isEmpty {
            drained?.resume()
            drained = nil
        }
    }

    private func updateMask(with frame: CVReadOnlyPixelBuffer, at time: CMTime) {
        guard renderer.needsSubject, !isMasking else { return }
        isMasking = true
        let current = generation
        Task {
            let result = try? await masker.mask(in: frame)
            isMasking = false
            if let result, current == generation { mask = (result, time) }
        }
    }

    // MARK: - Recording

    func startRecording(withSound: Bool) throws {
        guard recording == nil else { return }
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let sound = withSound && session.outputs.contains(audioOutput) ? audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mp4) : nil
        recording = try MovieWriter(url: url, width: Renderer.width, height: Renderer.heightInPixels, audioSettings: sound)
    }

    func finishRecording() async throws -> URL {
        guard let recording, !isFinishing else { throw Failure.notRecording }
        isFinishing = true
        defer {
            self.recording = nil
            isFinishing = false
        }
        if !pending.isEmpty { await withCheckedContinuation { drained = $0 } }
        try await recording.finish()
        return recording.url
    }

    #if targetEnvironment(simulator)
    private var simulatedCamera: SimulatedCamera?

    private func startSimulatedCamera(_ position: AVCaptureDevice.Position) {
        simulatedCamera = SimulatedCamera(position: position, queue: queue) { [weak self] frame, mask, time in
            self?.assumeIsolated {
                $0.mask = mask.map { ($0, time) }
                $0.isMasking = true
                $0.consume(frame, at: time)
            }
        }
    }
    #endif
}
