//
//  EffectLibraryTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation
import Pictures
import Testing
import UIKit
@testable import EmotionalCamera

struct EffectLibraryTests {
    @Test func identifiersAreUnique() {
        #expect(Set(Effect.library.map(\.id)).count == Effect.library.count)
    }

    @Test(arguments: Effect.library)
    func looksHaveExistingSprites(effect: Effect) {
        #expect(effect.looks.count == (effect.id == "fairy_lights" ? 4 : 3))
        for look in effect.looks {
            for name in look.emitters.flatMap(\.sprites) + [look.cover] {
                #expect(UIImage(named: name, in: .pictures, with: nil) != nil, "Missing sprite \(name)")
            }
        }
    }

    @Test func activeSpritesKeepTheirSlices() {
        func emitter(_ names: [String]) -> Emitter {
            Emitter(sprites: names, depth: 0...1, size: 0.1...0.2)
        }
        let names = (0..<SpriteStore.capacity).map { "sprite_\($0)" }
        let full = SpriteStore.allocation(for: [emitter(names)], keeping: [:])
        let next = SpriteStore.allocation(for: [emitter(Array(names.dropFirst())), emitter(["new"])], keeping: full)
        #expect(next.count == SpriteStore.capacity)
        #expect(Set(next.values).count == SpriteStore.capacity)
        #expect(next[.init(name: "new", blur: 0)] == full[.init(name: names[0], blur: 0)])
        for key in next.keys where key.name != "new" { #expect(next[key] == full[key]) }
        #expect(SpriteStore.allocation(for: [], keeping: next).isEmpty)
    }

    @Test func everyEffectKeepsAtLeastOneKind() {
        let emitters = Effect.library.flatMap { $0.looks[0].emitters }
        let slices = SpriteStore.allocation(for: emitters, keeping: [:])
        #expect(slices.count == SpriteStore.capacity)
        for emitter in emitters {
            if let first = emitter.sprites.first {
                #expect(slices[.init(name: first, blur: emitter.blur)] != nil, "Missing \(first)")
            }
        }
    }

    @Test func allSpritesFitIntoOneTexture() throws {
        let emitters = Effect.library.flatMap(\.looks).flatMap(\.emitters)
        try Renderer().setEmitters(emitters)
    }

    @Test(arguments: [(12, 1, true), (12, 31, true), (1, 14, true), (1, 15, false), (7, 4, false)])
    func treeIsFeaturedAroundTheNewYear(month: Int, day: Int, isFeatured: Bool) throws {
        let calendar = Calendar(identifier: .gregorian)
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
        let ids = Effect.featured(on: date, in: calendar).map(\.id)
        #expect(ids.contains("tree") == isFeatured)
        #expect(ids.prefix(3) == ["hearts_glass", "confetti_foil", "snow"])
        #expect(Set(ids).count == ids.count)
    }

    /// A wrong name in a season would silently hide an effect.
    @Test func seasonsNameRealEffects() throws {
        let calendar = Calendar(identifier: .gregorian)
        let start = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1)))
        let ids = Set((0..<365).flatMap { day in
            Effect.featured(on: start.addingTimeInterval(Double(day) * 86_400 + 43_200), in: calendar).map(\.id)
        })
        #expect(ids.count == 19)
    }
}
