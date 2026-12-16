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
import MetalPerformanceShaders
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
    nonisolated let clock = EffectClock()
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
    private weak var preview: PreviewPresenter?
    private var moving = false
    private var latest: (frame: Picture, window: Picture?, time: CMTime)?
    private var live: Input?
    /// A one-frame reserve absorbs completion jitter during recording. Never queue drawables.
    private var recorded: [(output: Texture, time: Double, effectTime: Double)] = []
    private var lastEffectTime = 0.0
    private var statistics = PreviewStatistics()
    private let copyQueue: any MTLCommandQueue
    private let scale: MPSImageBilinearScale

    private var firstFrame: CMTime?
    private var lastFrame: CMTime?
    /// The latest masks. A frame takes the one closest in time.
    private var masks: [(value: SubjectMask, time: CMTime)] = []
    private var isMasking = false
    /// A mask is ready a moment after its frame. Frames wait for it, otherwise the outline lags behind a moving head.
    private var waiting: [(frame: Picture, window: Picture?, time: CMTime, writer: MovieRecording?)] = []
    private static let framesToWait = 2
    private var generation = 0

    private var window: Placement?
    private var windowFrame: Picture?

    private var recording: MovieRecording?
    private var pool: CVPixelBufferPool?
    private var poolLimits: CFDictionary?
    private var microphoneConnected = false
    private var microphoneSettings: [String: Any]?
    private var onFailure: (@Sendable () -> Void)?
    private let loader = SpriteLoader()
    private let soundsReady = Task.detached(priority: .userInitiated) { _ = SoundBank.shared }
    private var bell: Bell?
    private var soundtrack = Soundtrack()
    private var samples = SoundSamples(silenceOf: 0)
    private let liveSound = LiveSound()
    private var microphoneHearsEffects = false
    private var mixesEffects = true
    private var isRunning = false
    /// Without the microphone the effects are recorded alone: the end of the sound written so far.
    private var soundEnd: CMTime?
    private var recordsMicrophone = false
    private var isFinishing = false
    // The first three slots belong exclusively to the writer, including during transitions.
    private let pending = (0..<6).map { _ in PendingFrame() }
    private let movieSlots = 0..<3
    private let previewSlots = 3..<6
    private(set) var receivedFrames = 0
    private var framesBeforeStart = 0
    private var stillRequest: CheckedContinuation<CGImage?, Never>?
    /// Frames missing in the current recording: late at the camera and skipped because the GPU was busy.
    private var lost = (late: 0, busy: 0, undrawn: 0)
    /// Time between a frame and its mask: how many frames, the sum and the longest, in seconds.
    private var maskAge = (count: 0, sum: 0.0, longest: 0.0)
    private static let log = Logger(subsystem: "EmotionalCamera", category: "recording")
    private var drained: CheckedContinuation<Void, Never>?

    /// Retain both the CV wrapper and its backing pixels until the GPU completes.
    private struct Texture {
        let picture: Picture
        let reference: CVMetalTexture
        let value: any MTLTexture

        init?(_ picture: Picture, renderer: Renderer) {
            guard let reference = renderer.texture(from: picture), let value = CVMetalTextureGetTexture(reference) else { return nil }
            self.picture = picture
            self.reference = reference
            self.value = value
        }
    }

    private struct Input {
        let time: Double
        let frame: Texture
        let mask: Texture?
        let window: Texture?
    }

    private final class PendingFrame {
        var input: Input?
        var time = CMTime.zero
        var effectTime = 0.0
        var writer: MovieRecording?
        var output: Texture?
        var still: (any MTLTexture)?
        var busy: Bool { input != nil || output != nil }
    }

    init() throws {
        renderer = try Renderer()
        guard let queue = renderer.device.makeCommandQueue() else { throw RendererError.setup }
        copyQueue = queue
        scale = MPSImageBilinearScale(device: renderer.device)
    }

    // MARK: - Setup

    func attach(_ presenter: PreviewPresenter) {
        preview = presenter
        updatePreview()
    }

    private func updatePreview() {
        DispatchQueue.main.async { [weak preview, moving, running = isRunning, trace = recording?.trace] in
            preview?.setRunning(running, moving: moving)
            trace?.step("display link updated, moving=\(moving)")
        }
    }

    func setEffects(_ emitters: [Emitter], bell: Bell?) async throws {
        try Task.checkCancellation()
        self.bell = bell
        await soundsReady.value
        let update = try await loader.prepare(emitters, keeping: renderer.sprites.slices, loadedTree: renderer.tree?.name, queue: renderer.queue)
        try Task.checkCancellation()
        try renderer.apply(update)
        soundtrack = Soundtrack(emitters, motion: self.bell, since: 0, continuing: soundtrack)
        updateLiveSound()
    }

    func setBell(_ motion: Bell, strike: Bool) {
        bell = motion
        guard firstFrame != nil, soundtrack.bell != nil else { return }
        soundtrack.update(motion, since: 0, strike: strike)
        updateLiveSound()
    }

    private func updateLiveSound() {
        guard isRunning, firstFrame != nil else { return }
        // Starting the output takes a moment: not on the camera queue.
        Task { [soundtrack, liveSound, tuning = renderer.tuning, clock] in
            await liveSound.play(soundtrack, tuning: tuning, clock: clock)
        }
    }

    func setTuning(_ tuning: EffectTuning) {
        renderer.tuning = tuning
        clock.setSpeed(tuning.speed, at: CMClockGetTime(CMClockGetHostTimeClock()).seconds)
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

    func setMark(_ isOn: Bool) throws {
        try renderer.setMark(isOn)
    }

    func setWindow(_ placement: Placement) {
        if window != nil { window = placement }
    }

    /// - Parameter window: place of the window with the other camera, or nil for one camera.
    func start(_ position: AVCaptureDevice.Position, window: Placement?, resolution: Resolution = .fullHD, withMicrophone: Bool) throws {
        if resolution != self.resolution { change(to: resolution) }
        self.window = window
        windowFrame = nil
        lastFrame = nil
        latest = nil
        live = nil
        recorded.removeAll(keepingCapacity: true)
        statistics = PreviewStatistics()
        framesBeforeStart = receivedFrames
        try? SoundSession.prepare()
        #if targetEnvironment(simulator)
        startSimulatedCameras(position)
        #else
        try configure(position, withMicrophone: withMicrophone)
        if !session.isRunning { session.startRunning() }
        #endif
        microphoneConnected = session.outputs.contains(audioOutput)
        refreshAudioSettings()
        if pool == nil { try preparePool() }
        isRunning = true
        updatePreview()
        updateLiveSound()
    }

    private func change(to resolution: Resolution) {
        pool = nil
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
        statistics.endMeasurement()
        pool = nil
        isRunning = false
        updatePreview()
        latest = nil
        live = nil
        recorded.removeAll(keepingCapacity: true)
        Task { [liveSound] in await liveSound.stop() }
        session.stopRunning()
        waiting = []
        #if targetEnvironment(simulator)
        simulatedCameras = []
        #endif
    }

    func refreshAudioSettings() {
        guard microphoneConnected else { return }
        microphoneSettings = audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mp4)
        microphoneHearsEffects = SoundSession.microphoneHearsEffects
    }

    /// After a call, another app with the camera, or a restart of the media services.
    func resume() {
        guard isRunning else { return }
        try? SoundSession.prepare()
        #if !targetEnvironment(simulator)
        if !session.isRunning { session.startRunning() }
        #endif
        refreshAudioSettings()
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

    func consume(_ frame: Picture, from output: ObjectIdentifier, at time: CMTime) {
        if output == ObjectIdentifier(windowOutput) {
            windowFrame = frame
        } else {
            consume(frame, at: time)
        }
    }

    /// Main camera frames set the pace of the picture.
    private func consume(_ frame: Picture, at time: CMTime) {
        guard time.isNumeric, lastFrame.map({ time > $0 }) ?? true else { return }
        if let lastFrame, (time - lastFrame).seconds > 0.025 { statistics.gaps += 1 }
        lastFrame = time
        receivedFrames += 1
        statistics.reportIfNeeded(late: lost.late, busy: lost.busy)
        let writer = isFinishing ? nil : recording.flatMap { time.seconds >= $0.trace.tap ? $0 : nil }
        writer?.start(at: time)
        updateMask(with: frame, at: time)
        // Keep the mask delay steady across the start of recording. Earlier frames remain preview-only.
        if writer != nil, waiting.count >= Self.framesToWait + movieSlots.count {
            lost.busy += 1
            onFailure.take()?()
            return
        }
        waiting.append((frame, windowFrame, time, writer))
        renderWaiting(leaving: renderer.needsSubject ? Self.framesToWait : 0)
    }

    private func renderWaiting(leaving count: Int) {
        while waiting.count > count {
            // A completion callback can be queued just behind this sample. Retry there.
            let slot = waiting.first?.writer == nil ? nil : movieSlots.first(where: { !pending[$0].busy })
            if waiting.first?.writer != nil, slot == nil { return }
            let next = waiting.removeFirst()
            let isFirst = firstFrame == nil
            if isFirst {
                firstFrame = next.time
                if let bell { soundtrack.update(bell, since: 0) }
            }
            let effectTime = clock.advance(to: next.time.seconds, speed: renderer.tuning.speed)
            if isFirst { updateLiveSound() }

            let animate = next.writer == nil && renderer.isMoving(at: effectTime, bell: bell)
            if moving != animate {
                moving = animate
                updatePreview()
            }
            guard let writer = next.writer, let slot else {
                if isFinishing { recorded.removeAll(keepingCapacity: true) }
                latest = (next.frame, next.window, next.time)
                continue
            }
            record {
                if writer.firstDraw { writer.trace.step("mask wait complete") }
                guard let source = input(next.frame, window: next.window, at: next.time),
                      let output = Texture(try makePicture(), renderer: renderer),
                      let commands = renderer.queue.makeCommandBuffer() else { throw RendererError.setup }
                if writer.firstDraw { writer.trace.step("first pool buffer ready") }
                let frame = pending[slot]
                frame.writer = writer
                frame.time = next.time
                frame.effectTime = effectTime
                frame.output = output
                draw(source, at: effectTime, slot: slot, into: output.value, using: commands)
                if writer.firstDraw {
                    writer.firstDraw = false
                    writer.trace.step("first draw encoded")
                }
                appendEffectSound(until: next.time)
                submit(commands, slot: slot)
            }
        }
    }

    /// Stop on a render failure instead of silently losing the rest of the movie.
    private func record(_ write: () throws -> Void) {
        do {
            try write()
        } catch {
            Self.log.error("Recording failed: \(error)")
            onFailure.take()?()
        }
    }

    func lostFrame(from output: ObjectIdentifier) {
        if output == ObjectIdentifier(videoOutput) { lost.late += 1 }
    }

    func consume(sound: Sound, at time: CMTime) {
        guard !isFinishing, let recording, recordsMicrophone else { return }
        guard firstFrame != nil, mixesEffects, !soundtrack.isEmpty, renderer.tuning.sound > 0, samples.read(sound) else {
            recording.append(sound, at: time)
            return
        }
        samples.add(soundtrack, at: time.seconds, tuning: renderer.tuning, timeline: clock.timeline)
        if let mixed = try? samples.buffer(at: time) { recording.append(mixed, at: time) }
    }

    private func input(_ frame: Picture, window: Picture?, at time: CMTime) -> Input? {
        guard let source = Texture(frame, renderer: renderer) else { return nil }
        func age(_ mask: (value: SubjectMask, time: CMTime)) -> Double { abs((time - mask.time).seconds) }
        var subject: Texture?
        if renderer.needsSubject, let mask = masks.min(by: { age($0) < age($1) }), age(mask) < 0.25 {
            maskAge = (maskAge.count + 1, maskAge.sum + age(mask), max(maskAge.longest, age(mask)))
            subject = Texture(mask.value.buffer, renderer: renderer)
        }
        return Input(time: time.seconds, frame: source, mask: subject, window: window.flatMap { Texture($0, renderer: renderer) })
    }

    nonisolated func display(_ refresh: PreviewPresenter.Refresh, from presenter: PreviewPresenter) {
        queue.async { [weak self] in
            self?.assumeIsolated { engine in
                guard engine.preview === presenter, engine.isRunning else { return }
                autoreleasepool { engine.display(refresh) }
            }
        }
    }

    private func display(_ refresh: PreviewPresenter.Refresh) {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        statistics.tick(refresh.target)
        let drawable = refresh.drawable
        guard let slot = previewSlots.first(where: { !pending[$0].busy }) else {
            statistics.skips += 1
            return
        }
        let commands: any MTLCommandBuffer
        let pts: Double
        // Keep animating the live picture until the first movie PTS is due.
        let cutoff = refresh.target - EffectClock.screenDelay + 1.0 / 120
        let early = recorded.count == 1 && recorded[0].time > cutoff
        if !recorded.isEmpty && (!early || isFinishing) {
            if recorded.count == 2 && recorded[1].time <= cutoff {
                recorded.removeFirst()
                statistics.skips += 1
            }
            let recorded = recorded.removeFirst()
            pts = recorded.time
            // Reuse the finished movie frame. Never submit screen work to the writer's queue.
            guard recorded.effectTime >= lastEffectTime, let copy = copyQueue.makeCommandBuffer() else {
                statistics.skips += 1
                return
            }
            live = nil
            latest = nil
            let source = recorded.output.value
            if source.width == drawable.texture.width && source.height == drawable.texture.height {
                guard let blit = copy.makeBlitCommandEncoder() else { statistics.skips += 1; return }
                blit.copy(from: source, to: drawable.texture)
                blit.endEncoding()
            } else {
                scale.encode(commandBuffer: copy, sourceTexture: source, destinationTexture: drawable.texture)
            }
            pending[slot].output = recorded.output
            lastEffectTime = recorded.effectTime
            commands = copy
        } else {
            let repeated = latest == nil
            guard !repeated || moving || (live != nil && recording != nil) || stillRequest != nil else { return }
            if let latest {
                live = input(latest.frame, window: latest.window, at: latest.time)
                self.latest = nil
            }
            guard let live, let buffer = renderer.queue.makeCommandBuffer() else { statistics.skips += 1; return }
            pts = live.time
            let time = clock.timeline.previewTime(at: refresh.target, after: lastEffectTime)
            guard !repeated || time > lastEffectTime || stillRequest != nil else { return }
            lastEffectTime = time
            draw(live, at: time, slot: slot, into: drawable.texture, using: buffer,
                 repeated: repeated, fast: refresh.fast)
            commands = buffer
        }
        #if !targetEnvironment(simulator)
        drawable.addPresentedHandler { [weak self] drawable in
            let time = drawable.presentedTime
            self?.queue.async { [weak self] in self?.assumeIsolated { $0.statistics.presented(at: time) } }
        }
        #endif
        commands.present(drawable)
        submit(commands, slot: slot)
        statistics.encoded(cpu: clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start, age: refresh.target - pts)
    }

    private func draw(_ source: Input, at time: Double, slot: Int, into target: any MTLTexture,
                      using commands: any MTLCommandBuffer, repeated: Bool = false, fast: Bool = false) {
        var second: Renderer.Window?
        if let window, let texture = source.window { second = Renderer.Window(picture: texture.value, placement: window) }
        pending[slot].input = source
        renderer.draw(frame: source.frame.value, mask: source.mask?.value, time: time, window: second,
                      bell: bell?.position(at: time), slot: slot, into: target, using: commands,
                      repeated: repeated, fast: fast)
        if stillRequest != nil { pending[slot].still = renderer.smallCopy(of: target, using: commands) }
    }

    private func submit(_ commands: any MTLCommandBuffer, slot: Int) {
        commands.addCompletedHandler { [self] commands in
            let drawn = commands.error == nil
            let gpu = commands.gpuEndTime - commands.gpuStartTime
            queue.async { self.assumeIsolated { $0.complete(slot, isDrawn: drawn, gpu: gpu) } }
        }
        commands.commit()
    }

    private func appendEffectSound(until time: CMTime) {
        guard let recording, !recordsMicrophone, recording.hasSound, firstFrame != nil else { return }
        let start = soundEnd ?? time
        let count = Int(((time - start).seconds * SoundBank.rate).rounded())
        soundEnd = start
        guard count > 0 else { return }
        samples.silence(count)
        samples.add(soundtrack, at: start.seconds, tuning: renderer.tuning, timeline: clock.timeline)
        if let buffer = try? samples.buffer(at: start) { recording.append(buffer, at: start) }
        soundEnd = start + CMTime(value: CMTimeValue(count), timescale: CMTimeScale(SoundBank.rate))
    }

    private func complete(_ number: Int, isDrawn: Bool, gpu: Double) {
        let frame = pending[number]
        frame.input = nil
        if let still = frame.still.take() {
            stillRequest.take()?.resume(returning: isDrawn ? Renderer.image(of: still) : nil)
        }
        let output = frame.output.take()
        guard let writer = frame.writer.take() else {
            statistics.completed(gpu: gpu)
            return
        }
        if let output, isDrawn {
            writer.append(output.picture, at: frame.time)
            if preview != nil, !isFinishing || latest == nil {
                if recorded.count == 2 {
                    recorded.removeFirst()
                    statistics.skips += 1
                }
                recorded.append((output, frame.time.seconds, frame.effectTime))
            }
        } else {
            lost.undrawn += 1
        }
        if waiting.first?.writer != nil {
            renderWaiting(leaving: isFinishing || !renderer.needsSubject ? 0 : Self.framesToWait)
        }
        if let drained, movieSlots.allSatisfy({ !pending[$0].busy }) {
            drained.resume()
            self.drained = nil
        }
    }

    private func updateMask(with frame: Picture, at time: CMTime) {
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

    // The GPU can render immediately, even while the encoder opens the file.
    private func preparePool() throws {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: resolution.width,
            kCVPixelBufferHeightKey as String: resolution.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any]
        ]
        guard CVPixelBufferPoolCreate(nil, nil, attributes as CFDictionary, &pool) == kCVReturnSuccess else {
            throw RendererError.setup
        }
        // Cap retained surfaces if storage stalls. Never block the camera waiting for a buffer.
        let limit = max(10, 256 * 1024 * 1024 / (resolution.width * resolution.height * 4))
        poolLimits = [kCVPixelBufferPoolAllocationThresholdKey: limit] as CFDictionary
        _ = try movieSlots.map { _ in try makePicture() }
    }

    private func makePicture() throws -> Picture {
        var pixels: CVPixelBuffer?
        guard let pool else { throw RendererError.setup }
        CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, poolLimits, &pixels)
        guard let pixels else { throw RendererError.setup }
        return Picture(pixels)
    }

    func startRecording(in folder: URL, withSound: Bool, mark: Bool, trace: RecordingTrace,
                        onFailure: @escaping @Sendable () -> Void = {}) throws {
        guard recording == nil, pool != nil else { throw Failure.notRecording }
        trace.step("camera queue")
        statistics.beginRecording(trace)
        try renderer.setMark(mark)
        trace.step("watermark ready")
        lost = (0, 0, 0)
        maskAge = (0, 0, 0)
        let url = folder.appending(path: ([UUID().uuidString, look?.sprite].compactMap(\.self) + ["mp4"]).joined(separator: "."))
        recordsMicrophone = withSound && microphoneConnected
        mixesEffects = !recordsMicrophone || !microphoneHearsEffects
        soundEnd = nil
        let effects: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundBank.rate, AVNumberOfChannelsKey: 1]
        let sound = recordsMicrophone ? microphoneSettings ?? effects
            : !soundtrack.isEmpty && renderer.tuning.sound > 0 ? effects : nil
        trace.step("audio settings")
        recording = MovieRecording(url: url, resolution: resolution, settings: .init(audio: sound), trace: trace, onFailure: onFailure)
        self.onFailure = onFailure
        // Camera delivery and the tap can cross before display or while a mask is computed.
        if let latest, latest.time.seconds >= trace.tap {
            waiting.insert((latest.frame, latest.window, latest.time, nil), at: 0)
            self.latest = nil
        }
        for index in waiting.indices where waiting[index].time.seconds >= trace.tap {
            waiting[index].writer = recording
            recording?.start(at: waiting[index].time)
        }
        renderWaiting(leaving: renderer.needsSubject ? Self.framesToWait : 0)
    }

    private func drain() async {
        if movieSlots.contains(where: { pending[$0].busy }) { await withCheckedContinuation { drained = $0 } }
    }

    func finishRecording() async throws -> URL {
        guard let recording, !isFinishing else { throw Failure.notRecording }
        isFinishing = true
        let stop = RecordingTrace()
        statistics.beginStop(stop)
        defer {
            statistics.endStop()
            self.recording = nil
            onFailure = nil
            isFinishing = false
        }
        renderWaiting(leaving: 0)
        await drain()
        stop.step("stop GPU drained")
        defer {
            stop.step("stop writer finished")
            Self.log.notice("Lost frames: late \(self.lost.late), GPU busy \(self.lost.busy), not drawn \(self.lost.undrawn); effects mixed \(self.mixesEffects); mask off by \(1000 * self.maskAge.sum / Double(max(1, self.maskAge.count)), format: .fixed(precision: 1)) ms, at most \(1000 * self.maskAge.longest, format: .fixed(precision: 1)); heat \(ProcessInfo.processInfo.thermalState.rawValue)")
        }
        return try await recording.finish()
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
