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
    private var masker = SubjectMasker()
    /// Both cameras can run at once.
    nonisolated static let supportsWindow: Bool = {
        #if targetEnvironment(simulator)
        true
        #else
        AVCaptureMultiCamSession.isMultiCamSupported
        #endif
    }()

    private var session = AVCaptureSession()
    private var startedAt = 0.0
    private var previewReady = false
    private var resolution = Resolution.fullHD
    private var look: PictureFrame.Look?
    private var reloadingFrame: Task<Void, Never>?
    private var videoOutput = AVCaptureVideoDataOutput()
    private var windowOutput = AVCaptureVideoDataOutput()
    private var audioOutput = AVCaptureAudioDataOutput()
    private lazy var delegate = CaptureDelegate(engine: self)
    private weak var preview: PreviewPresenter?
    private var previewGeneration = 0
    private var moving = false
    private var latest: (frame: Picture, window: Picture?, time: CMTime)?
    private var live: Input?
    /// A one-frame reserve absorbs completion jitter during recording. Never queue drawables.
    private var recorded: [(output: Texture, time: Double, effectTime: Double)] = []
    private var lastEffectTime = 0.0
    private var statistics = PreviewStatistics()
    private var copyQueue: any MTLCommandQueue
    private let scale: MPSImageBilinearScale

    private var firstFrame: CMTime?
    private var lastFrame: CMTime?
    /// The latest masks. A frame takes the one closest in time.
    private var masks: [(value: SubjectMask, time: CMTime)] = []
    private var isMasking = false
    /// A mask is ready a moment after its frame. Frames wait for it, otherwise the outline lags behind a moving head.
    private var waiting: [(frame: Picture, window: Picture?, time: CMTime, writer: MovieRecording?)] = []
    private var frameRate = 60
    private var framesToWait: Int { frameRate / 30 }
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
    private var pending = (0..<6).map { _ in PendingFrame() }
    private let movieSlots = 0..<3
    private let previewSlots = 3..<6
    private var recoveryStart: Double?
    private var lastRecoveryAsk = 0.0
    private var lastPreviewError: String?
    private var loggedPreviewError = false
    private(set) var receivedFrames = 0
    private var framesBeforeStart = 0
    private var stillRequest: CheckedContinuation<CGImage?, Never>?
    /// Frames missing in the current recording: late at the camera and skipped because the GPU was busy.
    private var lost = (late: 0, busy: 0, undrawn: 0, pool: 0)
    private var blockedSince: CMTime?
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

    private final class PendingFrame: @unchecked Sendable {
        var input: Input?
        var time = CMTime.zero
        var effectTime = 0.0
        var writer: MovieRecording?
        var output: Texture?
        var still: (any MTLTexture)?
        #if targetEnvironment(simulator)
        var simulatedBusy = false
        #endif
        var busy: Bool {
            if input != nil || output != nil { return true }
            #if targetEnvironment(simulator)
            return simulatedBusy
            #else
            return false
            #endif
        }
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
        previewGeneration += 1
        if let queue = renderer.device.makeCommandQueue() { copyQueue = queue }
        // Fresh preview slots keep late completions of the old presenter from touching them.
        for slot in previewSlots {
            pending[slot] = PendingFrame()
            renderer.forget(slot: slot)
        }
        recorded.removeAll(keepingCapacity: true)
        recoveryStart = nil
        lastRecoveryAsk = 0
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
    func start(_ position: AVCaptureDevice.Position, window: Placement?, resolution: Resolution = .fullHD, withMicrophone: Bool, simple: Bool = false) throws {
        try Task.checkCancellation()
        startedAt = CACurrentMediaTime()
        stop()
        previewReady = false
        firstFrame = nil
        masker = SubjectMasker()
        isMasking = false
        if resolution != self.resolution { change(to: resolution) }
        self.window = window
        lastFrame = nil
        statistics = PreviewStatistics()
        framesBeforeStart = receivedFrames
        do { try SoundSession.prepare() }
        catch { Self.log.error("Audio session: \(error)") }
        #if targetEnvironment(simulator)
        startSimulatedCameras(position)
        #else
        try configure(position, withMicrophone: withMicrophone, simple: simple)
        try Task.checkCancellation()
        session.startRunning()
        guard session.isRunning else { throw Failure.noCamera }
        #endif
        microphoneConnected = session.outputs.contains(audioOutput)
        refreshAudioSettings()
        try Task.checkCancellation()
        isRunning = true
        updatePreview()
        updateLiveSound()
    }

    private func change(to resolution: Resolution) {
        pool = nil
        self.resolution = resolution
        reloadingFrame?.cancel()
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
        recoveryStart = nil
        lastRecoveryAsk = 0
        Task { [liveSound] in await liveSound.stop() }
        generation += 1
        windowFrame = nil
        waiting = []
        masks = []
        stillRequest.take()?.resume(returning: nil)
        session.stopRunning()
        #if targetEnvironment(simulator)
        simulatedCameras = []
        #endif
    }

    func refreshAudioSettings() {
        guard microphoneConnected else { return }
        microphoneSettings = audioOutput.recommendedAudioSettingsForAssetWriter(writingTo: .mp4)
        microphoneHearsEffects = SoundSession.microphoneHearsEffects
    }

    func owns(_ id: ObjectIdentifier) -> Bool { ObjectIdentifier(session) == id }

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
    func waitForPicture() async throws {
        let current = generation
        while isRunning, current == generation {
            try Task.checkCancellation()
            if receivedFrames >= framesBeforeStart + 6, window == nil || windowFrame != nil,
               preview == nil || previewReady { return }
            try await Task.sleep(for: .milliseconds(16))
        }
        throw CancellationError()
    }

    nonisolated struct Plan: Equatable {
        let main: Int32
        let rate: Int
        let inset: Int32
        let insetRate: Int

        static func choices(width: Int32, dual: Bool, simple: Bool) -> [Plan] {
            if !dual {
                return (simple ? [30, 60] : [60, 30]).map { Plan(main: width, rate: $0, inset: 0, insetRate: 0) }
            }
            var plans = [Plan]()
            for main: Int32 in [1920, 1280] {
                for rate in [60, 30] {
                    for inset: Int32 in [1280, 960, 640, 1920] {
                        for insetRate in [60, 30] {
                            plans.append(Plan(main: main, rate: rate, inset: inset, insetRate: insetRate))
                        }
                    }
                }
            }
            return plans
        }
    }

    private func configure(_ position: AVCaptureDevice.Position, withMicrophone: Bool, simple: Bool) throws {
        let dual = window != nil
        guard !dual || Self.supportsWindow else { throw Failure.noCamera }
        let other: AVCaptureDevice.Position = position == .front ? .back : .front
        guard let main = Camera(position) else { throw Failure.noCamera }
        let inset = dual ? Camera(other) : nil
        for plan in Plan.choices(width: Int32(resolution.height), dual: dual, simple: simple) {
            try Task.checkCancellation()
            guard let primary = main.format(plan.main, rate: plan.rate, dual: dual) else { continue }
            let secondary = inset?.format(plan.inset, rate: plan.insetRate, dual: true)
            guard !dual || secondary != nil else { continue }
            session = dual ? AVCaptureMultiCamSession() : AVCaptureSession()
            videoOutput = AVCaptureVideoDataOutput()
            windowOutput = AVCaptureVideoDataOutput()
            audioOutput = AVCaptureAudioDataOutput()
            do {
                try build(primary, secondary, withMicrophone: withMicrophone)
            } catch {
                Self.log.error("Configuration failed: \(String(describing: error), privacy: .public)")
                continue
            }
            let hardware = session.hardwareCost
            let pressure = (session as? AVCaptureMultiCamSession)?.systemPressureCost ?? 0
            Self.log.notice("hardwareCost \(hardware), systemPressureCost \(pressure)")
            guard hardware <= 1, pressure <= 1 else { continue }
            return
        }
        throw Failure.noCamera
    }

    private func build(_ main: Selection, _ inset: Selection?, withMicrophone: Bool) throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.automaticallyConfiguresCaptureDeviceForWideColor = false
        session.automaticallyConfiguresApplicationAudioSession = false

        if inset == nil { session.sessionPreset = .inputPriority }
        try connect(main, to: videoOutput)
        if let inset { try connect(inset, to: windowOutput) }

        if withMicrophone, let microphone = AVCaptureDevice.default(for: .audio) {
            let input = try AVCaptureDeviceInput(device: microphone)
            if session.canAddInput(input), session.canAddOutput(audioOutput) {
                audioOutput.setSampleBufferDelegate(delegate, queue: queue)
                session.addInput(input)
                session.addOutput(audioOutput)
            }
        }
    }

    nonisolated struct Format {
        let width: Int32
        let height: Int32
        let sRGB: Bool
        let multiCam: Bool
        let fieldOfView: Float
        let rates: [ClosedRange<Double>]

        static func best(in formats: [Format], width: Int32, multiCam: Bool, rates: [Int] = [60, 30]) -> (index: Int, rate: Int)? {
            for rate in rates {
                let eligible = formats.indices.filter { index in
                    let format = formats[index]
                    return format.width == width && format.height * 16 == width * 9
                        && format.sRGB && (!multiCam || format.multiCam)
                        && format.rates.contains { $0.contains(Double(rate)) }
                }
                if let index = eligible.max(by: { formats[$0].fieldOfView < formats[$1].fieldOfView }) {
                    return (index, rate)
                }
            }
            return nil
        }
    }

    private typealias Selection = (camera: AVCaptureDevice, format: AVCaptureDevice.Format, rate: Int)

    private nonisolated struct Camera {
        let device: AVCaptureDevice
        let formats: [AVCaptureDevice.Format]
        let choices: [Format]

        init?(_ position: AVCaptureDevice.Position) {
            guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: position) else { return nil }
            device = camera
            formats = camera.formats
            choices = formats.map { format in
                let size = format.formatDescription.dimensions
                return Format(width: size.width, height: size.height, sRGB: format.supportedColorSpaces.contains(.sRGB),
                              multiCam: format.isMultiCamSupported, fieldOfView: format.videoFieldOfView,
                              rates: format.videoSupportedFrameRateRanges.map { $0.minFrameRate...$0.maxFrameRate })
            }
        }

        func format(_ width: Int32, rate: Int, dual: Bool) -> Selection? {
            guard let best = Format.best(in: choices, width: width, multiCam: dual, rates: [rate]) else { return nil }
            return (device, formats[best.index], rate)
        }
    }

    nonisolated static func supportsUltraHD(_ position: AVCaptureDevice.Position) -> Bool {
        #if targetEnvironment(simulator)
        true
        #else
        Camera(position).map { Format.best(in: $0.choices, width: 3840, multiCam: false) != nil } ?? false
        #endif
    }

    /// Connects a camera to an output: upright, the front camera mirrored.
    private func connect(_ selection: Selection, to output: AVCaptureVideoDataOutput) throws {
        let (camera, format, rate) = selection
        let position = camera.position
        let input = try AVCaptureDeviceInput(device: camera)
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(delegate, queue: queue)
        guard session.canAddInput(input) else { throw Failure.noCamera }
        session.addInputWithNoConnections(input)
        guard session.canAddOutput(output) else { throw Failure.noCamera }
        session.addOutputWithNoConnections(output)

        guard let port = input.ports.first(where: { $0.mediaType == .video }) else { throw Failure.noCamera }
        let connection = AVCaptureConnection(inputPorts: [port], output: output)
        guard session.canAddConnection(connection) else { throw Failure.noCamera }
        session.addConnection(connection)
        guard connection.isVideoRotationAngleSupported(90) else { throw Failure.noCamera }
        connection.videoRotationAngle = 90
        if connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = position == .front
        }

        try camera.lockForConfiguration()
        camera.activeFormat = format
        camera.activeColorSpace = .sRGB
        let duration = CMTime(value: 1, timescale: CMTimeScale(rate))
        camera.activeVideoMinFrameDuration = duration
        camera.activeVideoMaxFrameDuration = duration
        camera.unlockForConfiguration()
        // Frame durations alone do not reduce the session's reserved hardware budget.
        input.videoMinFrameDurationOverride = duration
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        if output === videoOutput { frameRate = rate }
        Self.log.notice("Camera \(position.rawValue) width \(format.formatDescription.dimensions.width) at \(rate) fps")
    }

    // MARK: - Frames

    func consume(_ frame: Picture, from output: ObjectIdentifier, at time: CMTime) {
        guard isRunning else { return }
        if output == ObjectIdentifier(windowOutput) {
            if windowFrame == nil {
                Self.log.notice("First window frame after \(CACurrentMediaTime() - self.startedAt) s")
            }
            windowFrame = frame
        } else if output == ObjectIdentifier(videoOutput) {
            consume(frame, at: time)
        }
    }

    /// Main camera frames set the pace of the picture.
    private func consume(_ frame: Picture, at time: CMTime) {
        guard time.isNumeric, lastFrame.map({ time > $0 }) ?? true else { return }
        if let lastFrame, (time - lastFrame).seconds > 1.5 / Double(frameRate) { statistics.gaps += 1 }
        if lastFrame == nil {
            Self.log.notice("First frame after \(CACurrentMediaTime() - self.startedAt) s")
        }
        lastFrame = time
        receivedFrames += 1
        statistics.reportIfNeeded(late: lost.late, busy: lost.busy)
        let writer = isFinishing ? nil : recording.flatMap { time.seconds >= $0.trace.tap ? $0 : nil }
        writer?.start(at: time)
        updateMask(with: frame, at: time)
        // Keep the mask delay steady across the start of recording. Earlier frames remain preview-only.
        if writer != nil, waiting.count >= framesToWait + movieSlots.count {
            lost.busy += 1
            skippedFrame(at: time)
            return
        }
        waiting.append((frame, windowFrame, time, writer))
        renderWaiting(leaving: renderer.needsSubject ? framesToWait : 0)
    }

    /// The encoder may hold every surface while warming up. Keep capture timestamps
    /// and retry on the next frame without blocking capture or growing the pool.
    private func skippedFrame(at time: CMTime) {
        guard let blockedSince else {
            self.blockedSince = time
            if lost.busy + lost.pool == 1 {
                Self.log.notice("Recording backpressure: GPU busy \(self.lost.busy), pool full \(self.lost.pool)")
            }
            return
        }
        if (time - blockedSince).seconds >= 3, let stop = onFailure.take() {
            Self.log.error("Recording stalled for three seconds")
            stop()
        }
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
                guard let picture = try makePicture() else {
                    lost.pool += 1
                    skippedFrame(at: next.time)
                    return
                }
                guard let source = input(next.frame, window: next.window, at: next.time),
                      let output = Texture(picture, renderer: renderer),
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
                blockedSince = nil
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
        let cutoff = refresh.target - EffectClock.screenDelay + 0.5 / Double(frameRate)
        let early = recorded.count == 1 && recorded[0].time > cutoff
        if !recorded.isEmpty && (!early || isFinishing) {
            if recorded.count == 2 && recorded[1].time <= cutoff {
                recorded.removeFirst()
                statistics.skips += 1
            }
            let recorded = recorded.removeFirst()
            pts = recorded.time
            // Also when this frame comes too late to be shown. Otherwise the live picture moves the effects on,
            // the next frame is late again, and the old picture stays until the end of the recording.
            live = nil
            latest = nil
            // Reuse the finished movie frame. Never submit screen work to the writer's queue.
            guard recorded.effectTime >= lastEffectTime, let copy = copyQueue.makeCommandBuffer() else {
                statistics.skips += 1
                return
            }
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
        let presenterGeneration = previewGeneration
        drawable.addPresentedHandler { [weak self] drawable in
            let time = drawable.presentedTime
            self?.queue.async { [weak self] in
                self?.assumeIsolated { engine in
                    guard engine.previewGeneration == presenterGeneration else { return }
                    engine.statistics.presented(at: time)
                }
            }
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
        let frame = pending[slot]
        let current = generation
        let isPreview = previewSlots.contains(slot)
        let previewFrame = isPreview && frame.input != nil && (window == nil || frame.input?.window != nil)
        commands.addCompletedHandler { [self] commands in
            let error = commands.error
            let drawn = error == nil
            let failure = error.map { String(describing: $0) }
            let gpu = commands.gpuEndTime - commands.gpuStartTime
            queue.async {
                self.assumeIsolated { engine in
                    if previewFrame, drawn, current == engine.generation { engine.previewReady = true }
                    engine.complete(frame, slot: slot, isPreview: isPreview, isDrawn: drawn, error: failure, gpu: gpu)
                }
            }
        }
        commands.commit()
    }

    private func previewFailed(_ error: String) {
        lastPreviewError = error
        guard !loggedPreviewError else { return }
        loggedPreviewError = true
        Self.log.error("Preview command buffer failed: \(error, privacy: .public)")
    }

    /// Seconds without a new picture on the screen while movie frames go on.
    private var quiet: Double {
        guard recording != nil, !isFinishing, let recoveryStart else { return 0 }
        return CACurrentMediaTime() - max(recoveryStart, statistics.lastShown)
    }

    var isPreviewStopped: Bool { quiet > 0.5 }

    private func checkPreviewRecovery() {
        guard recording != nil, !isFinishing, preview != nil else { return }
        let now = CACurrentMediaTime()
        if recoveryStart == nil { recoveryStart = now }
        guard isPreviewStopped, now - lastRecoveryAsk >= 0.25 else { return }
        lastRecoveryAsk = now
        let busy = previewSlots.filter { pending[$0].busy }.count
        let tickAge = now - statistics.lastTick
        let shownAge = now - statistics.lastShown
        let error = lastPreviewError ?? "none"
        Self.log.error("Preview stopped for \(self.quiet, format: .fixed(precision: 2)) s: last display link tick \(tickAge, format: .fixed(precision: 2)) s ago, last shown picture \(shownAge, format: .fixed(precision: 2)) s ago, busy preview slots \(busy), last preview error \(error, privacy: .public)")
        Task { [preview] in await preview?.recover() }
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

    private func complete(_ frame: PendingFrame, slot: Int, isPreview: Bool, isDrawn: Bool, error: String?, gpu: Double) {
        frame.input = nil
        let still = frame.still.take()
        let output = frame.output.take()
        let writer = frame.writer.take()
        // A replaced preview frame may only release what it still owns.
        guard pending[slot] === frame else { return }
        if let still {
            stillRequest.take()?.resume(returning: isDrawn ? Renderer.image(of: still) : nil)
        }
        if isPreview {
            if let error {
                previewFailed(error)
            } else {
                #if targetEnvironment(simulator)
                statistics.pictureShown()
                #endif
            }
        }
        guard let writer else {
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
            checkPreviewRecovery()
        } else {
            lost.undrawn += 1
        }
        if waiting.first?.writer != nil {
            renderWaiting(leaving: isFinishing || !renderer.needsSubject ? 0 : framesToWait)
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
        Task { [masker] in
            let result = try? await masker.mask(in: frame)
            guard current == generation else { return }
            isMasking = false
            if let result { add(result, at: time) }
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
        let limit = resolution == .ultraHD ? 8 : 16
        poolLimits = [kCVPixelBufferPoolAllocationThresholdKey: limit] as CFDictionary
    }

    private func makePicture() throws -> Picture? {
        var pixels: CVPixelBuffer?
        guard let pool else { throw RendererError.setup }
        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, poolLimits, &pixels)
        if status == kCVReturnWouldExceedAllocationThreshold { return nil }
        guard status == kCVReturnSuccess, let pixels else {
            Self.log.error("Recording buffer allocation failed: \(status)")
            throw RendererError.setup
        }
        return Picture(pixels)
    }

    func startRecording(in folder: URL, withSound: Bool, mark: Bool, trace: RecordingTrace,
                        onFailure: @escaping @Sendable () -> Void = {}) throws {
        guard recording == nil, isRunning else { throw Failure.notRecording }
        if pool == nil { try preparePool() }
        trace.step("camera queue")
        statistics.beginRecording(trace)
        try renderer.setMark(mark)
        trace.step("watermark ready")
        blockedSince = nil
        lost = (0, 0, 0, 0)
        maskAge = (0, 0, 0)
        recoveryStart = nil
        lastRecoveryAsk = 0
        lastPreviewError = nil
        loggedPreviewError = false
        let url = folder.appending(path: ([UUID().uuidString, look?.sprite].compactMap(\.self) + ["mp4"]).joined(separator: "."))
        recordsMicrophone = withSound && microphoneConnected
        mixesEffects = !recordsMicrophone || !microphoneHearsEffects
        soundEnd = nil
        let effects: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundBank.rate, AVNumberOfChannelsKey: 1]
        let sound = recordsMicrophone ? microphoneSettings ?? effects
            : !soundtrack.isEmpty && renderer.tuning.sound > 0 ? effects : nil
        trace.step("audio settings")
        recording = MovieRecording(url: url, resolution: resolution, settings: .init(audio: sound, frameRate: frameRate), trace: trace, onFailure: onFailure)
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
        renderWaiting(leaving: renderer.needsSubject ? framesToWait : 0)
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
            recoveryStart = nil
            lastRecoveryAsk = 0
        }
        renderWaiting(leaving: 0)
        await drain()
        stop.step("stop GPU drained")
        defer {
            stop.step("stop writer finished")
            Self.log.notice("Lost frames: late \(self.lost.late), GPU busy \(self.lost.busy), not drawn \(self.lost.undrawn), pool full \(self.lost.pool); effects mixed \(self.mixesEffects); mask off by \(1000 * self.maskAge.sum / Double(max(1, self.maskAge.count)), format: .fixed(precision: 1)) ms, at most \(1000 * self.maskAge.longest, format: .fixed(precision: 1)); heat \(ProcessInfo.processInfo.thermalState.rawValue)")
        }
        return try await recording.finish()
    }

    #if targetEnvironment(simulator)
    private var silentStarts = 0

    func simulateNotification(_ name: Notification.Name) {
        NotificationCenter.default.post(name: name, object: session)
    }

    func simulateMissingFrames(starts: Int) {
        silentStarts = starts
    }

    private var simulatedCameras: [SimulatedCamera] = []
    private var simulatedDelay = 0.0

    /// An iPhone that gives 30 frames per second, each of them late.
    func simulateSlowCamera(delay: Double) {
        frameRate = 30
        simulatedDelay = delay
    }

    /// How old the camera picture on the screen is, in seconds.
    var shownAge: Double { CACurrentMediaTime() - statistics.lastPicture }

    /// Fault hooks for preview recovery tests.
    func simulatePreviewStop() async {
        let presenter = preview
        await MainActor.run { presenter?.simulateStop() }
    }

    func simulatePreviewBusy() {
        for slot in previewSlots { pending[slot].simulatedBusy = true }
    }

    private func startSimulatedCameras(_ position: AVCaptureDevice.Position) {
        if silentStarts > 0 { silentStarts -= 1; return }
        let current = generation
        simulatedCameras = [SimulatedCamera(position: position, resolution: resolution, rate: frameRate, queue: queue) { [weak self] frame, mask, time in
            self?.assumeIsolated {
                guard current == $0.generation else { return }
                let time = time - CMTime(seconds: $0.simulatedDelay, preferredTimescale: time.timescale)
                if let mask { $0.add(mask, at: time) }
                $0.isMasking = true
                $0.consume(frame, at: time)
            }
        }]
        guard window != nil else { return }
        simulatedCameras.append(SimulatedCamera(position: position == .front ? .back : .front, queue: queue) { [weak self] frame, _, _ in
            self?.assumeIsolated { if current == $0.generation { $0.windowFrame = frame } }
        })
    }
    #endif
}
