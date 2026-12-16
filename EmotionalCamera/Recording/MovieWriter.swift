//
//  MovieWriter.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import OSLog

/// Writes composited frames and microphone samples to an MP4 file with their capture timestamps.
/// Not thread-safe: confined to the recording task.
nonisolated final class MovieWriter {
    static let colors = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]

    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInputPixelBufferAdaptor
    private let audio: AVAssetWriterInput?
    private var start: CMTime?
    /// Absorb short encoder stalls without blocking capture or growing indefinitely at 4K.
    private var backlog: [(picture: Picture, time: CMTime)] = []
    private var wroteVideo = false
    var isEmpty: Bool { !wroteVideo && backlog.isEmpty }
    private(set) var droppedFrames = 0
    private(set) var droppedSounds = 0

    private let trace: RecordingTrace?

    init(url: URL, resolution: Resolution, audioSettings: [String: Any]?, frameRate: Int = 60, trace: RecordingTrace? = nil) throws {
        self.trace = trace
        self.url = url
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        trace?.step("writer created")
        self.writer = writer
        // If the app is closed or the writer fails, the file can be played up to the last fragment.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: resolution.codec,
            AVVideoWidthKey: resolution.width,
            AVVideoHeightKey: resolution.height,
            AVVideoColorPropertiesKey: Self.colors,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: resolution.bitRate(resolution.codec, frameRate: frameRate),
                AVVideoExpectedSourceFrameRateKey: frameRate,
                // With reordered frames a missing frame can break the next fragment, and the whole recording with it (-16341).
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        // Without this the writer holds back one track to wait for the other, and live frames are lost.
        videoInput.expectsMediaDataInRealTime = true
        // CameraEngine supplies Metal-compatible buffers from its own preallocated pool.
        video = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: nil)
        audio = audioSettings.map { settings in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            return input
        }
        for input in [videoInput, audio].compactMap(\.self) {
            guard writer.canAdd(input) else { throw RendererError.setup }
            writer.add(input)
        }
        trace?.step("writer inputs ready")
        guard writer.startWriting() else { throw writer.error ?? RendererError.setup }
        trace?.step("startWriting returned")
    }

    /// Anchor both tracks to the first camera PTS, before its mask and GPU work.
    func startSessionIfNeeded(at time: CMTime) {
        guard start == nil else { return }
        start = time
        writer.startSession(atSourceTime: time)
        trace?.step("startSession returned")
    }

    func append(_ frame: Picture, at time: CMTime) throws {
        backlog.append((frame, time))
        try flushVideo()
        if backlog.count > 2 {
            backlog.removeLast()
            droppedFrames += 1
        }
    }

    private func flushVideo() throws {
        while let next = backlog.first, try isReady(video.assetWriterInput) {
            guard video.append(next.picture.pixels, withPresentationTime: next.time) else { throw writer.error ?? RendererError.setup }
            backlog.removeFirst()
            if !wroteVideo { trace?.step("first video appended") }
            wroteVideo = true
        }
    }

    func append(_ sound: Sound, at time: CMTime) throws {
        guard let audio, let start, time >= start else { return }
        if try isReady(audio) {
            guard audio.append(sound.sample) else { throw writer.error ?? RendererError.setup }
        } else {
            droppedSounds += 1
        }
    }

    // A cold encoder can release several frames at once. Pace the consumer only.
    func waitForInput(video isVideo: Bool) async throws {
        guard let input = isVideo ? video.assetWriterInput : audio, start != nil else { return }
        let deadline = ContinuousClock.now + .seconds(3)
        while try !isReady(input) {
            guard ContinuousClock.now < deadline else { throw RendererError.setup }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    private func isReady(_ input: AVAssetWriterInput) throws -> Bool {
        if writer.status != .writing { throw writer.error ?? RendererError.setup }
        return input.isReadyForMoreMediaData
    }

    func cancel() {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url)
    }

    func finish() async throws {
        if writer.status == .writing {
            audio?.markAsFinished()
            // Only stopping may wait for the encoder. Leave the camera queue free meanwhile.
            let deadline = ContinuousClock.now + .seconds(1)
            while !backlog.isEmpty {
                try flushVideo()
                if backlog.isEmpty { break }
                if ContinuousClock.now >= deadline {
                    droppedFrames += backlog.count
                    backlog.removeAll()
                    break
                }
                try await Task.sleep(for: .milliseconds(4))
            }
            video.assetWriterInput.markAsFinished()
            await writer.finishWriting()
        }
        guard writer.status == .completed else { throw writer.error ?? RendererError.setup }
    }
}

/// Capture submits in PTS order per track. Only the consumer ever touches AVAssetWriter.
nonisolated final class MovieRecording {
    private enum Sample: Sendable {
        case start(CMTime)
        case video(Picture, CMTime)
        case audio(Sound, CMTime)
    }

    // Immutable AVFoundation settings passed once to the writer task.
    nonisolated struct Settings: @unchecked Sendable {
        let audio: [String: Any]?
        let frameRate: Int
    }

    private let input: AsyncStream<Sample>.Continuation
    private let result: Task<URL, Error>
    let trace: RecordingTrace
    let hasSound: Bool
    private var started = false
    private var firstOutput = true
    private var firstSound = true
    var firstDraw = true

    init(url: URL, resolution: Resolution, settings: Settings, trace: RecordingTrace,
         onFailure: @escaping @Sendable () -> Void) {
        self.trace = trace
        hasSound = settings.audio != nil
        let (stream, input) = AsyncStream.makeStream(of: Sample.self)
        self.input = input
        result = Task.detached(priority: .userInitiated) {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                trace.step("directory ready")
                let writer = try MovieWriter(url: url, resolution: resolution, audioSettings: settings.audio, frameRate: settings.frameRate, trace: trace)
                for await sample in stream {
                    switch sample {
                    case .start(let time): writer.startSessionIfNeeded(at: time)
                    case let .video(picture, time):
                        try await writer.waitForInput(video: true)
                        try writer.append(picture, at: time)
                    case let .audio(sound, time):
                        try await writer.waitForInput(video: false)
                        try writer.append(sound, at: time)
                    }
                }
                guard !writer.isEmpty else {
                    writer.cancel()
                    throw CameraEngine.Failure.notRecording
                }
                try await writer.finish()
                RecordingTrace.log.notice("Writer dropped video \(writer.droppedFrames), sound \(writer.droppedSounds)")
                return url
            } catch {
                input.finish()
                if case CameraEngine.Failure.notRecording = error { throw error }
                RecordingTrace.log.error("Writer failed: \(error)")
                onFailure()
                if await Recordings.isPlayable(url) { return url }
                try? FileManager.default.removeItem(at: url)
                throw error
            }
        }
    }

    func start(at time: CMTime) {
        guard !started else { return }
        started = true
        trace.step("first camera frame")
        input.yield(.start(time))
    }

    func append(_ picture: Picture, at time: CMTime) {
        if firstOutput {
            firstOutput = false
            trace.step("first GPU completion")
        }
        input.yield(.video(picture, time))
    }

    func append(_ sound: Sound, at time: CMTime) {
        if firstSound {
            firstSound = false
            trace.step("first audio sample")
        }
        input.yield(.audio(sound, time))
    }

    func finish() async throws -> URL {
        input.finish()
        return try await result.value
    }

    deinit { input.finish() }
}
