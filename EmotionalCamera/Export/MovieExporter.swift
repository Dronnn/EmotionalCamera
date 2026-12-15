//
//  MovieExporter.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Writes a copy of a video with other settings.
nonisolated enum MovieExporter {
    enum Failure: Error { case noVideo, noWatermark }

    @concurrent
    static func export(_ source: URL, with settings: ExportSettings, marked: Bool = false, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let movie = AVURLAsset(url: source)
        let duration = try await movie.load(.duration)
        guard let picture = try await movie.loadTracks(withMediaType: .video).first else { throw Failure.noVideo }
        let sound = try await movie.loadTracks(withMediaType: .audio).first

        let size = try await picture.load(.naturalSize)
        let stamp = marked ? Watermark.Stamp(width: Int(size.width), height: Int(size.height), window: PictureFrame.window(of: source)) : nil
        if marked, stamp == nil { throw Failure.noWatermark }

        let reader = try AVAssetReader(asset: movie)
        let start = CMTime(seconds: settings.trim?.lowerBound ?? 0, preferredTimescale: 48_000)
        let end = min(duration, CMTime(seconds: settings.trim?.upperBound ?? duration.seconds, preferredTimescale: 48_000))
        reader.timeRange = CMTimeRange(start: start, end: end)
        let pictures = reader.outputProvider(for: AVAssetReaderTrackOutput(track: picture, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        ]))
        let sounds = sound.map { reader.outputProvider(for: AVAssetReaderTrackOutput(track: $0, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM])) }

        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        let pictureReceiver = writer.inputReceiver(for: AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.format == .hevc ? AVVideoCodecType.hevc : .h264,
            AVVideoWidthKey: settings.resolution.width,
            AVVideoHeightKey: settings.resolution.height,
            AVVideoColorPropertiesKey: MovieWriter.colors,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.bitRate,
                AVVideoExpectedSourceFrameRateKey: settings.frameRate,
            ],
        ]))
        let soundReceiver = sounds.map { _ in
            writer.inputReceiver(for: AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: ExportSettings.soundBitRate,
            ]))
        }

        // Each of the two tasks below is the only user of its pair.
        let picturePair = Pair(from: pictures, to: pictureReceiver)
        let soundPair = sounds.flatMap { sounds in soundReceiver.map { Pair(from: sounds, to: $0) } }

        try reader.start()
        try writer.start()
        writer.startSession(atSourceTime: start)
        do {
            try await withThrowingTaskGroup { group in
                group.addTask {
                    let length = (end - start).seconds
                    var pace = FramePace(start: start, rate: settings.frameRate)
                    while let sample = try await picturePair.from.next() {
                        try Task.checkCancellation()
                        let time = sample.presentationTimeStamp
                        guard time.isNumeric, let moment = pace.moment(for: time), moment < end else { continue }
                        guard let frame = try Self.retimed(sample, at: moment, stamp: stamp) else { continue }
                        try await picturePair.to.append(frame)
                        progress(min(1, (time - start).seconds / length))
                    }
                    picturePair.to.finish()
                }
                if let soundPair {
                    group.addTask {
                        while let sample = try await soundPair.from.next() {
                            try Task.checkCancellation()
                            if sample.presentationTimeStamp.isNumeric { try await soundPair.to.append(sample) }
                        }
                        soundPair.to.finish()
                    }
                }
                try await group.waitForAll()
            }
            writer.endSession(atSourceTime: end)
            await writer.finishWriting()
            if let error = writer.error { throw error }
            return url
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private struct Pair<From, To>: @unchecked Sendable {
        let from: From
        let to: To
    }

    /// Picks frames for a lower frame rate and gives them even times.
    struct FramePace {
        let start: CMTime
        let rate: Int
        private var next = 0

        init(start: CMTime, rate: Int) {
            self.start = start
            self.rate = rate
        }

        /// The new time of a frame, or nil to skip it.
        mutating func moment(for time: CMTime) -> CMTime? {
            // At 60 nothing is skipped or moved.
            if rate == 60 { return time }
            let passed = (time - start).seconds * Double(rate)
            // Half a recorded frame of tolerance.
            guard passed >= Double(next) - Double(rate) / 120 else { return nil }
            next = max(next, Int((passed + Double(rate) / 120).rounded(.down)))
            defer { next += 1 }
            return start + CMTime(value: CMTimeValue(next), timescale: CMTimeScale(rate))
        }
    }

    private static func retimed(_ sample: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>, at time: CMTime, stamp: Watermark.Stamp?) throws -> CMReadySampleBuffer<CMSampleBuffer.DynamicContent>? {
        nonisolated(unsafe) var copy: CMSampleBuffer?
        try sample.withUnsafeSampleBuffer { sample in
            guard sample.numSamples > 0 else { return }
            // The reader gives its own copy of every frame, so it can be changed.
            if let stamp, let frame = sample.imageBuffer { stamp.apply(to: frame) }
            copy = try CMSampleBuffer(copying: sample, withNewTiming: [CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: time, decodeTimeStamp: .invalid)])
        }
        guard let copy else { return nil }
        nonisolated(unsafe) let fresh = copy
        return CMReadySampleBuffer(unsafeBuffer: fresh)
    }
}
