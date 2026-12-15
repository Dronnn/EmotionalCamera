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
}
