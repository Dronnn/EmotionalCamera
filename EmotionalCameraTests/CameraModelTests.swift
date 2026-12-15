//
//  CameraModelTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Foundation
import Testing
@testable import EmotionalCamera

@MainActor
struct CameraModelTests {
    private let model = CameraModel(pro: Pro(isOwned: true))
    private let hearts = Effect.library[0], snow = Effect.library[2]

    @Test func tapTurnsEffectOnAndOff() throws {
        model.toggle(hearts)
        #expect(hearts.looks.indices.contains(try #require(model.look(of: hearts))))
        model.toggle(hearts)
        #expect(model.look(of: hearts) == nil)
    }

    @Test func tapPicksDifferentLooks() {
        let looks = (0..<60).compactMap { _ in
            model.toggle(hearts)
            defer { model.toggle(hearts) }
            return model.look(of: hearts)
        }
        #expect(Set(looks).count == hearts.looks.count)
    }

    @Test func choosingReplacesTheLook() {
        model.choose(1, of: hearts)
        model.choose(2, of: hearts)
        #expect(model.look(of: hearts) == 2)
        #expect(model.active.count == 1)
    }

    @Test func severalEffectsWorkTogether() {
        model.toggle(hearts)
        model.toggle(snow)
        #expect(model.active.map(\.effect.id) == [hearts.id, snow.id])
        model.toggle(hearts)
        #expect(model.active.map(\.effect.id) == [snow.id])
    }

    /// Playback needs the GPU and the neural engine: nothing may run under the result.
    @Test func cameraRestsWhileTheResultIsShown() async throws {
        await model.start()
        try await Task.sleep(for: .seconds(0.5))
        await model.startRecording()
        try await Task.sleep(for: .seconds(0.7))
        await model.stopRecording()
        guard case .result = model.phase else {
            Issue.record("No result: \(model.phase)")
            return
        }
        let engine = try #require(model.engine)
        try await Task.sleep(for: .seconds(0.2))
        let before = await engine.receivedFrames
        // Coming back to the app must not start the camera either.
        await model.start()
        try await Task.sleep(for: .seconds(0.7))
        #expect(await engine.receivedFrames == before)

        await model.discardResult()
        try await Task.sleep(for: .seconds(0.7))
        #expect(model.phase == .ready)
        #expect(await engine.receivedFrames > before)
    }

    /// Without a microphone the video still has the sound of the effects.
    @Test func recordsTheSoundOfEffects() async throws {
        model.choose(0, of: try #require(Effect.library.first { $0.id == "firework_show" }))
        model.tuning.sound = 0.6
        await model.start()
        try await Task.sleep(for: .seconds(0.5))
        await model.startRecording()
        try await Task.sleep(for: .seconds(2.5))
        await model.stopRecording()
        guard case let .result(url) = model.phase else {
            Issue.record("No result: \(model.phase)")
            return
        }
        let movie = AVURLAsset(url: url)
        let track = try #require(try await movie.loadTracks(withMediaType: .audio).first)
        #expect(abs(try await track.load(.timeRange).duration.seconds - movie.load(.duration).seconds) < 0.15)
        let file = try AVAudioFile(forReading: url), buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let samples = UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))
        #expect(samples.contains { abs($0) > 0.05 })
        await model.discardResult()
    }

    /// A heavy frame is still loading when the finger leaves the button.
    @Test func stopDuringPreparationEndsTheRecording() async throws {
        await model.start()
        model.toggle(PictureFrame.library[0])
        let start = Task { await model.startRecording() }
        await Task.yield()
        #expect(!model.isRecording, "The time starts with the first frame, not with the touch")
        await model.stopRecording()
        await start.value
        #expect(!model.isRecording)
        #expect(!model.lostRecording)
        await model.discardResult()
    }

    @Test func recordingWaitsForTheCameraChange() async {
        await model.start()
        let change = Task { await model.flip() }
        await Task.yield()
        await model.startRecording()
        #expect(!model.isRecording)
        await change.value
        #expect(model.position == .back)
        await model.startRecording()
        #expect(model.isRecording)
        await model.stopRecording()
        await model.discardResult()
    }

    @Test func recordsInUltraHD() async throws {
        defer { UserDefaults.standard.removeObject(forKey: "records4K") }
        await model.start()
        await model.toggleResolution()
        #expect(model.resolution == .ultraHD)
        await model.startRecording()
        try await Task.sleep(for: .seconds(1))
        await model.stopRecording()
        guard case let .result(url) = model.phase else {
            Issue.record("No result: \(model.phase)")
            return
        }
        let export = ExportModel(source: url)
        await export.load()
        #expect(export.resolutions == [.hd, .fullHD, .ultraHD])
        #expect(export.settings.resolution == .ultraHD)
        #expect(try await export.file(marked: false) == url)
        await model.discardResult()
        await model.toggleWindow()
        #expect(model.resolution == .fullHD)
        await model.toggleWindow()
        #expect(model.resolution == .ultraHD)
    }
}
