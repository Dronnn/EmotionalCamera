//
//  CameraEngine.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Metal
import OSLog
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
    /// Both cameras can run at once.
    nonisolated static var supportsWindow: Bool {
        #if targetEnvironment(simulator)
        true
        #else
        AVCaptureMultiCamSession.isMultiCamSupported
        #endif
    }

    /// 4K at 60 frames per second works only in a session for one camera.
    private static func makeSession(for resolution: Resolution) -> AVCaptureSession {
        resolution != .ultraHD && AVCaptureMultiCamSession.isMultiCamSupported ? AVCaptureMultiCamSession() : AVCaptureSession()
    }

    private var session = makeSession(for: .fullHD)
    private var resolution = Resolution.fullHD
    private var look: PictureFrame.Look?
    private var reloadingFrame: Task<Void, Never>?
    private var videoOutput = AVCaptureVideoDataOutput()
    private var windowOutput = AVCaptureVideoDataOutput()
    private var audioOutput = AVCaptureAudioDataOutput()
    private lazy var delegate = CaptureDelegate(engine: self)
    private var preview: PreviewPresenter?

    private var firstFrame: CMTime?
    /// The latest masks. A frame takes the one closest in time.
    private var masks: [(value: SubjectMask, time: CMTime)] = []
    private var isMasking = false
    /// A mask is ready a moment after its frame. Frames wait for it, otherwise the outline lags behind a moving head.
    private var waiting: [(frame: CVReadOnlyPixelBuffer, window: CVReadOnlyPixelBuffer?, time: CMTime)] = []
    private static let framesToWait = 2
    private var generation = 0

    private var window: Placement?
    private var windowFrame: CVReadOnlyPixelBuffer?

    private var recording: MovieWriter?
    private var onFailure: (@Sendable () -> Void)?
    private let loader = SpriteLoader()
    private let soundsReady = Task.detached(priority: .userInitiated) { _ = SoundBank.shared }
    private var bell: Bell?
    private var soundtrack = Soundtrack()
    private var samples = SoundSamples(silenceOf: 0)
    private let liveSound = LiveSound()
    private var mixesEffects = true
    private var isRunning = false
    /// Without the microphone the effects are recorded alone: the end of the sound written so far.
    private var soundEnd: CMTime?
    private var recordsMicrophone = false
    private var isFinishing = false
    private let pending = [PendingFrame(), PendingFrame(), PendingFrame()]
    private(set) var receivedFrames = 0
    private var framesBeforeStart = 0
    private var stillRequest: CheckedContinuation<CGImage?, Never>?
    /// Frames missing in the current recording: late at the camera and skipped because the GPU was busy.
    private var lost = (late: 0, busy: 0, undrawn: 0)
    /// Time between a frame and its mask: how many frames, the sum and the longest, in seconds.
    private var maskAge = (count: 0, sum: 0.0, longest: 0.0)
    private static let log = Logger(subsystem: "EmotionalCamera", category: "recording")
    private var drained: CheckedContinuation<Void, Never>?

    /// Keeps everything the GPU reads or writes alive until it is done.
    private final class PendingFrame {
        var frame: CVReadOnlyPixelBuffer?
        var window: CVReadOnlyPixelBuffer?
        var textures: [CVMetalTexture] = []
        var time = CMTime.zero
        var output: CVMutablePixelBuffer?
        var still: (any MTLTexture)?
    }

    init() throws {
        renderer = try Renderer()
    }

    // MARK: - Setup

    func attach(_ layer: sending CAMetalLayer) {
        preview = PreviewPresenter(layer: layer, device: renderer.device)
    }

    func setEffects(_ emitters: [Emitter], bell: Bell?) async throws {
        try Task.checkCancellation()
        self.bell = bell
        await soundsReady.value
        let update = try await loader.prepare(emitters, keeping: renderer.sprites.slices, loadedTree: renderer.tree?.name, queue: renderer.queue)
        try Task.checkCancellation()
        try renderer.apply(update)
        soundtrack = Soundtrack(emitters, motion: self.bell, since: firstFrame?.seconds ?? 0, continuing: soundtrack)
        updateLiveSound()
    }

    func setBell(_ motion: Bell, strike: Bool) {
        bell = motion
        guard let firstFrame, soundtrack.bell != nil else { return }
        soundtrack.update(motion, since: firstFrame.seconds, strike: strike)
        updateLiveSound()
    }

    private func updateLiveSound() {
        guard isRunning, let firstFrame else { return }
        // Starting the output takes a moment: not on the camera queue.
        Task { [soundtrack, liveSound, tuning = renderer.tuning] in
            await liveSound.play(soundtrack, since: firstFrame.seconds, tuning: tuning)
        }
    }

    func setTuning(_ tuning: EffectTuning) {
        renderer.tuning = tuning
        updateLiveSound()
    }

    func setFrame(_ look: PictureFrame.Look?) async throws {
        try Task.checkCancellation()
        self.look = look
        guard let look else {
            renderer.border = nil
            return
        }
        let border = try await loader.border(look, width: resolution.width, height: resolution.height, queue: renderer.queue)
        try Task.checkCancellation()
        guard self.look == look else { return }
        renderer.border = border
    }

    func setOverlay(_ layers: [OverlayLayer]) {
        renderer.setOverlay(layers)
    }

    func setWindow(_ placement: Placement) {
        if window != nil { window = placement }
    }

    /// - Parameter window: place of the window with the other camera, or nil for one camera.
    func start(_ position: AVCaptureDevice.Position, window: Placement?, resolution: Resolution = .fullHD, withMicrophone: Bool) throws {
        if resolution != self.resolution { change(to: resolution) }
        self.window = window
        windowFrame = nil
        framesBeforeStart = receivedFrames
        try? SoundSession.prepare()
        #if targetEnvironment(simulator)
        startSimulatedCameras(position)
        #else
        try configure(position, withMicrophone: withMicrophone)
        if !session.isRunning { session.startRunning() }
        #endif
        isRunning = true
        updateLiveSound()
    }

    private func change(to resolution: Resolution) {
        self.resolution = resolution
        session.stopRunning()
        session = Self.makeSession(for: resolution)
        // Outputs cannot move: the old session still holds them when it goes away.
        videoOutput = AVCaptureVideoDataOutput()
        windowOutput = AVCaptureVideoDataOutput()
        audioOutput = AVCaptureAudioDataOutput()
        if let look { reloadingFrame = Task { try? await setFrame(look) } }
    }

    func stop() {
        isRunning = false
        Task { [liveSound] in await liveSound.stop() }
        session.stopRunning()
        waiting = []
        #if targetEnvironment(simulator)
        simulatedCameras = []
        #endif
    }

    /// After a call, another app with the camera, or a restart of the media services.
    func resume() {
        guard isRunning else { return }
        try? SoundSession.prepare()
        #if !targetEnvironment(simulator)
        if !session.isRunning { session.startRunning() }
        #endif
        updateLiveSound()
    }

    /// A small copy of the next picture on the screen. It covers the change of cameras.
    func still() async -> CGImage? {
        guard isRunning, stillRequest == nil else { return nil }
        Task {
            try? await Task.sleep(for: .milliseconds(200))
            stillRequest.take()?.resume(returning: nil)
        }
        return await withCheckedContinuation { stillRequest = $0 }
    }

    /// Waits until the started cameras deliver pictures and the exposure has settled.
    func waitForPicture() async {
        for _ in 0..<120 where receivedFrames < framesBeforeStart + 6 || (window != nil && windowFrame == nil) {
            try? await Task.sleep(for: .milliseconds(16))
        }
    }

    private func configure(_ position: AVCaptureDevice.Position, withMicrophone: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        session.automaticallyConfiguresApplicationAudioSession = false

        for case let input as AVCaptureDeviceInput in session.inputs where input.device.hasMediaType(.video) {
            session.removeInput(input)
        }
        for output in [videoOutput, windowOutput] where session.outputs.contains(output) {
            session.removeOutput(output)
        }
        try connect(position, to: videoOutput, width: Int32(resolution.height))
        if window != nil { try connect(position == .front ? .back : .front, to: windowOutput, width: 1280) }

        if withMicrophone, !session.outputs.contains(audioOutput), let microphone = AVCaptureDevice.default(for: .audio) {
            let input = try AVCaptureDeviceInput(device: microphone)
            if session.canAddInput(input), session.canAddOutput(audioOutput) {
                audioOutput.setSampleBufferDelegate(delegate, queue: queue)
                session.addInput(input)
                session.addOutput(audioOutput)
            }
        }

        // Two cameras may ask for more than the hardware gives: slow down the window, never the main picture.
        if window != nil, let session = session as? AVCaptureMultiCamSession, session.hardwareCost > 1,
           let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position == .front ? .back : .front) {
            try camera.lockForConfiguration()
            camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
            camera.unlockForConfiguration()
        }
        masks = []
        waiting = []
        generation += 1
    }

    private nonisolated static func formats(of camera: AVCaptureDevice, width: Int32) -> [AVCaptureDevice.Format] {
        camera.formats.filter { format in
            let size = format.formatDescription.dimensions
            return size.width == width && size.height * 16 == width * 9
                && format.supportedColorSpaces.contains(.sRGB)
                && format.videoSupportedFrameRateRanges.contains { $0.maxFrameRate >= 60 }
        }
    }

    nonisolated static func supportsUltraHD(_ position: AVCaptureDevice.Position) -> Bool {
        #if targetEnvironment(simulator)
        true
        #else
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position).map { !formats(of: $0, width: 3840).isEmpty } ?? false
        #endif
    }

    /// Connects a camera to an output: upright, 60 frames per second, the front camera mirrored.
    private func connect(_ position: AVCaptureDevice.Position, to output: AVCaptureVideoDataOutput, width: Int32) throws {
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else { throw Failure.noCamera }
        let isMulti = session is AVCaptureMultiCamSession
        // The widest field of view among the suitable formats.
        let formats = Self.formats(of: camera, width: width).filter { !isMulti || $0.isMultiCamSupported }
        guard let format = formats.max(by: { $0.videoFieldOfView < $1.videoFieldOfView }) else { throw Failure.noCamera }

        let input = try AVCaptureDeviceInput(device: camera)
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddInput(input), session.canAddOutput(output) else { throw Failure.noCamera }
        session.addInputWithNoConnections(input)
        session.addOutputWithNoConnections(output)

        guard let port = input.ports(for: .video, sourceDeviceType: camera.deviceType, sourceDevicePosition: position).first else { throw Failure.noCamera }
        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(connection) else { throw Failure.noCamera }
        session.addConnection(connection)
        if connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
        }

        try camera.lockForConfiguration()
        camera.activeFormat = format
        camera.activeColorSpace = .sRGB
        camera.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 60)
        camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        if !isMulti || output === videoOutput { camera.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 60) }
        camera.unlockForConfiguration()
    }

    // MARK: - Frames

    func consume(_ frame: CVReadOnlyPixelBuffer, from output: ObjectIdentifier, at time: CMTime) {
        if output == ObjectIdentifier(windowOutput) {
            windowFrame = frame
        } else {
            consume(frame, at: time)
        }
    }

    /// Main camera frames set the pace of the picture.
    private func consume(_ frame: CVReadOnlyPixelBuffer, at time: CMTime) {
        receivedFrames += 1
        guard !isFinishing else { return }
        updateMask(with: frame, at: time)
        waiting.append((frame, windowFrame, time))
        renderWaiting(leaving: renderer.needsSubject ? Self.framesToWait : 0)
    }

    private func renderWaiting(leaving count: Int) {
        while waiting.count > count {
            let next = waiting.removeFirst()
            // Three frames on the GPU is the limit; later ones are dropped.
            guard let slot = pending.firstIndex(where: { $0.frame == nil }) else {
                lost.busy += 1
                continue
            }
            record { try render(next.frame, window: next.window, at: next.time, slot: slot) }
        }
    }

    /// A writer that failed once never recovers: say it at once and not at the end of a long recording.
    private func record(_ write: () throws -> Void) {
        do {
            try write()
        } catch {
            Self.log.error("Recording failed: \(error)")
            if recording?.hasFailed == true { onFailure.take()?() }
        }
    }

    func lostFrame(from output: ObjectIdentifier) {
        if output == ObjectIdentifier(videoOutput) { lost.late += 1 }
    }

    func consume(sound: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>, at time: CMTime) {
        guard !isFinishing, let recording, recordsMicrophone else { return }
        guard let firstFrame, mixesEffects, !soundtrack.isEmpty, renderer.tuning.sound > 0, samples.read(sound) else {
            record { try recording.append(sound, at: time) }
            return
        }
        samples.add(soundtrack, at: (time - firstFrame).seconds, tuning: renderer.tuning)
        if let mixed = try? samples.buffer(at: time) { record { try recording.append(mixed, at: time) } }
    }

    private func render(_ frame: CVReadOnlyPixelBuffer, window windowFrame: CVReadOnlyPixelBuffer?, at time: CMTime, slot: Int) throws {
        let start = firstFrame ?? time
        if firstFrame == nil {
            firstFrame = start
            if let bell { soundtrack.update(bell, since: start.seconds) }
            updateLiveSound()
        }
        let drawable = recording == nil ? preview?.takeDrawable() : nil
        guard recording != nil || drawable != nil else { return }
        guard let input = renderer.texture(from: frame), let inputTexture = CVMetalTextureGetTexture(input),
              let commands = renderer.queue.makeCommandBuffer()
        else { return }
        let pending = pending[slot]
        pending.textures.removeAll(keepingCapacity: true)
        pending.textures.append(input)

        var maskTexture: (any MTLTexture)?
        func age(_ mask: (value: SubjectMask, time: CMTime)) -> Double { abs((time - mask.time).seconds) }
        if renderer.needsSubject, let mask = masks.min(by: { age($0) < age($1) }), age(mask) < 0.25, let texture = renderer.texture(from: mask.value.buffer) {
            maskAge = (maskAge.count + 1, maskAge.sum + age(mask), max(maskAge.longest, age(mask)))
            pending.textures.append(texture)
            maskTexture = CVMetalTextureGetTexture(texture)
        }

        var windowLayer: Renderer.Window?
        if let window, let windowFrame, let texture = renderer.texture(from: windowFrame), let picture = CVMetalTextureGetTexture(texture) {
            pending.textures.append(texture)
            windowLayer = Renderer.Window(picture: picture, placement: window)
        }

        // While recording, the finished frame goes to the screen from `complete`: waiting for a drawable here would cost frames.
        var output: CVMutablePixelBuffer?
        var target = drawable?.texture
        if let recording {
            let buffer = try recording.makeBuffer()
            guard let texture = renderer.texture(from: buffer) else { return }
            pending.textures.append(texture)
            target = CVMetalTextureGetTexture(texture)
            output = consume buffer
        }
        guard let target else { return }

        renderer.draw(frame: inputTexture, mask: maskTexture, time: (time - start).seconds, window: windowLayer,
                      bell: bell?.position(at: time.seconds), slot: slot, into: target, using: commands)
        pending.still = stillRequest == nil ? nil : renderer.smallCopy(of: target, using: commands)
        if let drawable {
            commands.present(drawable)
        }

        if output != nil {
            recording?.startSessionIfNeeded(at: time)
            appendEffectSound(until: time)
        }
        pending.frame = frame
        pending.window = windowFrame
        pending.time = time
        pending.output = consume output
        commands.addCompletedHandler { [self] commands in
            // In the background the GPU refuses the work: such a frame has no picture.
            let isDrawn = commands.error == nil
            queue.async { self.assumeIsolated { $0.complete(slot, isDrawn: isDrawn) } }
        }
        commands.commit()
    }

    private func appendEffectSound(until time: CMTime) {
        guard let recording, !recordsMicrophone, recording.hasSound, let firstFrame else { return }
        let start = soundEnd ?? time
        let count = Int(((time - start).seconds * SoundBank.rate).rounded())
        soundEnd = start
        guard count > 0 else { return }
        samples.silence(count)
        samples.add(soundtrack, at: (start - firstFrame).seconds, tuning: renderer.tuning)
        if let buffer = try? samples.buffer(at: start) { record { try recording.append(buffer, at: start) } }
        soundEnd = start + CMTime(value: CMTimeValue(count), timescale: CMTimeScale(SoundBank.rate))
    }

    private func complete(_ number: Int, isDrawn: Bool) {
        let frame = pending[number]
        frame.frame = nil
        frame.window = nil
        frame.textures.removeAll(keepingCapacity: true)
        if let still = frame.still.take() {
            stillRequest.take()?.resume(returning: isDrawn ? Renderer.image(of: still) : nil)
        }
        if !isDrawn { lost.undrawn += 1 }
        if let output = frame.output.take(), isDrawn {
            let picture = CVReadOnlyPixelBuffer(output)
            record { try recording?.append(picture, at: frame.time) }
            preview?.show(picture)
        }
        if let drained, pending.allSatisfy({ $0.frame == nil }) {
            drained.resume()
            self.drained = nil
        }
    }

    private func updateMask(with frame: CVReadOnlyPixelBuffer, at time: CMTime) {
        guard renderer.needsSubject, !isMasking else { return }
        isMasking = true
        let current = generation
        Task {
            let result = try? await masker.mask(in: frame)
            isMasking = false
            if let result, current == generation { add(result, at: time) }
        }
    }

    private func add(_ mask: SubjectMask, at time: CMTime) {
        masks.append((mask, time))
        if masks.count > 4 { masks.removeFirst() }
    }

    // MARK: - Recording

    /// - Parameter onFailure: called once if the video cannot be written any more.
    func startRecording(in folder: URL, withSound: Bool, onFailure: @escaping @Sendable () -> Void = {}) async throws {
        await reloadingFrame?.value
        guard recording == nil else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Frames from before the touch are not part of the video.
        renderWaiting(leaving: 0)
        lost = (0, 0, 0)
        maskAge = (0, 0, 0)
        let url = folder.appending(path: ([UUID().uuidString, look?.sprite].compactMap(\.self) + ["mp4"]).joined(separator: "."))
        recordsMicrophone = withSound && session.outputs.contains(audioOutput)
        mixesEffects = !recordsMicrophone || !SoundSession.microphoneHearsEffects
        soundEnd = nil
        let effects: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundBank.rate, AVNumberOfChannelsKey: 1]
        let sound = recordsMicrophone ? audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mp4) ?? effects
            : !soundtrack.isEmpty && renderer.tuning.sound > 0 ? effects : nil
        recording = try MovieWriter(url: url, resolution: resolution, audioSettings: sound)
        self.onFailure = onFailure
    }

    private func drain() async {
        if pending.contains(where: { $0.frame != nil }) { await withCheckedContinuation { drained = $0 } }
    }

    func finishRecording() async throws -> URL {
        guard let recording, !isFinishing else { throw Failure.notRecording }
        isFinishing = true
        defer {
            self.recording = nil
            onFailure = nil
            isFinishing = false
        }
        // The last frames need a free place on the GPU.
        await drain()
        renderWaiting(leaving: 0)
        await drain()
        guard !recording.isEmpty else {
            Self.log.error("Nothing recorded: writer dropped \(recording.droppedFrames), not drawn \(self.lost.undrawn)")
            recording.cancel()
            throw Failure.notRecording
        }
        Self.log.notice("Lost frames: late \(self.lost.late), GPU busy \(self.lost.busy), writer \(recording.droppedFrames); sounds \(recording.droppedSounds); effects mixed \(self.mixesEffects); mask off by \(1000 * self.maskAge.sum / Double(max(1, self.maskAge.count)), format: .fixed(precision: 1)) ms, at most \(1000 * self.maskAge.longest, format: .fixed(precision: 1)); heat \(ProcessInfo.processInfo.thermalState.rawValue)")
        do {
            try await recording.finish()
        } catch {
            Self.log.error("Recording ended early: \(error)")
            // Everything up to the last fragment is in the file.
            guard await Recordings.isPlayable(recording.url) else { throw error }
        }
        return recording.url
    }

    #if targetEnvironment(simulator)
    private var simulatedCameras: [SimulatedCamera] = []

    private func startSimulatedCameras(_ position: AVCaptureDevice.Position) {
        simulatedCameras = [SimulatedCamera(position: position, resolution: resolution, queue: queue) { [weak self] frame, mask, time in
            self?.assumeIsolated {
                if let mask { $0.add(mask, at: time) }
                $0.isMasking = true
                $0.consume(frame, at: time)
            }
        }]
        guard window != nil else { return }
        simulatedCameras.append(SimulatedCamera(position: position == .front ? .back : .front, queue: queue) { [weak self] frame, _, _ in
            self?.assumeIsolated { $0.windowFrame = frame }
        })
    }
    #endif
}
