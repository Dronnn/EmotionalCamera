//
//  MovieExporterTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Testing
@testable import EmotionalCamera

@Suite(.serialized)
struct MovieExporterTests {
    /// Two seconds of moving picture with sound.
    private func recording(rate: Int = 60) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1]
        let writer = try MovieWriter(url: url, resolution: .fullHD, audioSettings: settings, frameRate: rate)
        let frames = try (0..<4).map { step in try makeBuffer(width: 1080, height: 1920) { x, y in (UInt8(x * 255), UInt8(y * 255), UInt8(step * 60)) } }
        let samples = 48_000 / rate
        for index in 0..<(2 * rate) {
            let time = CMTime(value: CMTimeValue(index), timescale: CMTimeScale(rate))
            writer.startSessionIfNeeded(at: time)
            try writer.append(frames[index % 4], at: time)
            var sound = SoundSamples(silenceOf: samples)
            sound.frames[0] = (0..<samples).map { sin(Float($0) / 12) * 0.3 }
            try writer.append(sound.buffer(at: time), at: time)
            try await Task.sleep(for: .milliseconds(12))
        }
        try await writer.finish()
        return url
    }

    @MainActor @Test func thirtyFrameRecordingKeepsItsRate() async throws {
        let source = try await recording(rate: 30)
        defer { try? FileManager.default.removeItem(at: source) }
        let model = ExportModel(source: source)
        await model.load()
        #expect(model.frameRates == [24, 30])
        #expect(model.settings.frameRate == 30)
        #expect(try await model.file() == source)
        model.settings.frameRate = 24
        let copy = try await model.file()
        defer { try? FileManager.default.removeItem(at: copy) }
        let movie = AVURLAsset(url: copy)
        #expect(abs(try await movie.load(.duration).seconds - 2) < 0.1)
        let track = try #require(try await movie.loadTracks(withMediaType: .video).first)
        #expect(abs(try await track.load(.nominalFrameRate) - 24) < 1)
    }

    /// The source is written in real time: the virtual machines of GitHub encode slower than 60 frames per second.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
    func writesWithTheChosenSettings() async throws {
        let source = try await recording()
        let original = try await gaps(in: AVURLAsset(url: source))
        let cases: [(ExportSettings, CMVideoCodecType, Int, Double)] = [
            (ExportSettings(trim: 0.5...1.5, frameRate: 24, resolution: .hd, quality: .small, format: .hevc), kCMVideoCodecType_HEVC, 24, 1),
            (ExportSettings(frameRate: 30, resolution: .fullHD, quality: .medium, format: .h264), kCMVideoCodecType_H264, 60, 2),
        ]
        for (settings, codec, count, seconds) in cases {
            let url = try await MovieExporter.export(source, with: settings) { _ in }
            let movie = AVURLAsset(url: url)
            let track = try #require(try await movie.loadTracks(withMediaType: .video).first)
            #expect(try await track.load(.naturalSize) == CGSize(width: settings.resolution.width, height: settings.resolution.height))
            #expect(try await track.load(.formatDescriptions).first?.mediaSubType.rawValue == codec)
            #expect(abs(try await movie.load(.duration).seconds - seconds) < 0.1)
            #expect(try await movie.loadTracks(withMediaType: .audio).count == 1)
            let gaps = try await gaps(in: movie)
            // Slow test machines lose frames while the source is recorded.
            if original.frames == 120 {
                #expect(abs(gaps.frames - count) <= 3, "\(gaps.frames) frames")
                #expect(gaps.longest < 1.5 / Double(settings.frameRate) + 0.02)
            }
            try FileManager.default.removeItem(at: url)
        }
        try FileManager.default.removeItem(at: source)
    }

    @Test(arguments: [24, 30])
    func lowerRatesAreEven(rate: Int) {
        var pace = MovieExporter.FramePace(start: .zero, rate: rate)
        let times = (0..<600).compactMap { pace.moment(for: CMTime(value: CMTimeValue($0), timescale: 60))?.seconds }
        #expect(abs(times.count - rate * 10) <= 1)
        #expect(zip(times, times.dropFirst()).allSatisfy { abs($1 - $0 - 1 / Double(rate)) < 0.0001 })
    }

    @Test func smallerSettingsGiveSmallerFiles() {
        let original = ExportSettings()
        for smaller in [ExportSettings(trim: 1...5), .init(frameRate: 30), .init(resolution: .hd), .init(quality: .medium), .init(format: .hevc)] {
            #expect(smaller.estimatedSize(of: 10) < original.estimatedSize(of: 10))
        }
    }
}
