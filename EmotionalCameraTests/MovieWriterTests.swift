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
        let writer = try MovieWriter(url: url, width: 1080, height: 1920, audioSettings: withSound ? sound : nil)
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

    @Test func writesPictureAndSound() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = try await write(seconds: 1, withSound: true)
        let video = try #require(try await movie.loadTracks(withMediaType: .video).first)
        #expect(try await movie.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await video.load(.naturalSize) == CGSize(width: 1080, height: 1920))
        #expect(abs(try await movie.load(.duration).seconds - 1) < 0.1)
    }

    @Test func writesWithoutSound() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        let movie = try await write(seconds: 0.5, withSound: false)
        #expect(try await movie.loadTracks(withMediaType: .audio).isEmpty)
        #expect(try await movie.loadTracks(withMediaType: .video).count == 1)
    }
}
