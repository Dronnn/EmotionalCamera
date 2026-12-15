//
//  CameraModelTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Testing
@testable import EmotionalCamera

@MainActor
struct CameraModelTests {
    private let model = CameraModel()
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
}
