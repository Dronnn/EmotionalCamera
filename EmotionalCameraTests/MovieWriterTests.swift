//
//  MovieWriterTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Testing
@testable import EmotionalCamera

struct MovieWriterTests {
    private let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")

    private func write(seconds: Double, withSound: Bool) async throws -> AVURLAsset {
        let sound: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1]
        let writer = try MovieWriter(url: url, resolution: .fullHD, audioSettings: withSound ? sound : nil)
        let start = CMTime(seconds: 100, preferredTimescale: 600)
        let frame = try makeBuffer(width: 1080, height: 1920) { x, _ in (UInt8(x * 255), 80, 120) }
        for index in 0..<Int(seconds * 60) {
            let time = start + CMTime(value: CMTimeValue(index), timescale: 60)
            writer.startSessionIfNeeded(at: time)
            try writer.append(frame, at: time)
            if withSound { try writer.append(silence(at: time, frames: 800), at: time) }
            try await Task.sleep(for: .milliseconds(8))
        }
        try await writer.finish()
        return AVURLAsset(url: url)
    }

    private func silence(at time: CMTime, frames: Int) throws -> CMReadySampleBuffer<CMSampleBuffer.DynamicContent> {
        let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 1, interleaved: true)!
        let data = try CMBlockBuffer(length: frames * 2)
        try data.fillDataBytes(with: 0)
        let sample = try CMSampleBuffer(
            dataBuffer: data, formatDescription: format.formatDescription, numSamples: frames,
            presentationTimeStamp: time, packetDescriptions: []
        )
        return CMReadySampleBuffer(unsafeBuffer: sample)
    }

    /// Reordered frames together with a missing one broke long recordings.
    @Test func framesAreNotReordered() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let writer = try MovieWriter(url: url, resolution: .fullHD, audioSettings: nil)
        writer.startSessionIfNeeded(at: .zero)
        let frame = try makeBuffer(width: 1080, height: 1920) { _, _ in (60, 90, 120) }
        for index in 0..<60 where index % 7 != 3 {
            try writer.append(frame, at: CMTime(value: CMTimeValue(index), timescale: 60))
            try await Task.sleep(for: .milliseconds(8))
        }
        try await writer.finish()
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        #expect(try await !track.load(.requiresFrameReordering))
    }

    @Test func writesPictureAndSound() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = try await write(seconds: 1, withSound: true)
        let video = try #require(try await movie.loadTracks(withMediaType: .video).first)
        #expect(try await movie.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await video.load(.naturalSize) == CGSize(width: 1080, height: 1920))
        #expect(abs(try await movie.load(.duration).seconds - 1) < 0.1)
    }

    /// As on a phone: frames come in real time, the microphone is late and delivers in chunks.
    /// The virtual machines of GitHub encode slower than 60 frames per second, so this runs on real hardware only.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil), arguments: [0.05, 0.4])
    func losesNoFramesWhenSoundIsLate(delay: Double) async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let sound: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1]
        let writer = try MovieWriter(url: url, resolution: .fullHD, audioSettings: sound)
        let start = CMTime(seconds: 100, preferredTimescale: 48_000)
        let frames = try (0..<8).map { step in
            try makeBuffer(width: 1080, height: 1920) { x, y in (UInt8(x * 255), UInt8(y * 255), UInt8(step * 30)) }
        }
        let clock = ContinuousClock(), begin = clock.now, count = 240
        var chunk = 0
        for index in 0..<count {
            try await Task.sleep(until: begin + .seconds(Double(index) / 60), clock: clock)
            let time = start + CMTime(value: CMTimeValue(index * 800), timescale: 48_000)
            writer.startSessionIfNeeded(at: time)
            try writer.append(frames[index % 8], at: time)
            while Double(chunk) * 1024 / 48_000 + delay < Double(index) / 60 {
                let soundTime = start + CMTime(value: CMTimeValue(chunk * 1024), timescale: 48_000)
                try writer.append(silence(at: soundTime, frames: 1024), at: soundTime)
                chunk += 1
            }
        }
        #expect(writer.droppedFrames == 0, "Lost \(writer.droppedFrames) frames of \(count)")
        #expect(writer.droppedSounds == 0)
        try await writer.finish()
        let gaps = try await gaps(in: AVURLAsset(url: url))
        #expect(gaps.frames == count)
        #expect(gaps.longest < 0.02, "The longest pause between frames is \(gaps.longest) s")
    }

    @Test func writesWithoutSound() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = try await write(seconds: 0.5, withSound: false)
        #expect(try await movie.loadTracks(withMediaType: .audio).isEmpty)
        #expect(try await movie.loadTracks(withMediaType: .video).count == 1)
    }
}

/// Counts the frames of a movie and finds the longest pause between them.
func gaps(in movie: AVURLAsset) async throws -> (frames: Int, longest: Double) {
    let track = try #require(try await movie.loadTracks(withMediaType: .video).first)
    let reader = try AVAssetReader(asset: movie)
    let provider = reader.outputProvider(for: AVAssetReaderTrackOutput(track: track, outputSettings: nil))
    try reader.start()
    var times: [Double] = []
    while let sample = try await provider.next() {
        // The reader also returns empty markers.
        if sample.withUnsafeSampleBuffer({ $0.numSamples }) > 0 { times.append(sample.presentationTimeStamp.seconds) }
    }
    times.sort()
    return (times.count, zip(times, times.dropFirst()).map { $1 - $0 }.max() ?? 0)
}
