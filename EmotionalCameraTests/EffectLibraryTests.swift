//
//  EffectLibraryTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Testing
import UIKit
@testable import EmotionalCamera

struct EffectLibraryTests {
    @Test func identifiersAreUnique() {
        #expect(Set(Effect.library.map(\.id)).count == Effect.library.count)
    }

    @Test(arguments: Effect.library)
    func hasThreeLooksWithExistingSprites(effect: Effect) {
        #expect(effect.looks.count == 3)
        for look in effect.looks {
            for name in look.emitters.flatMap(\.sprites) + [look.cover] {
                #expect(UIImage(named: name) != nil, "Missing sprite \(name)")
            }
        }
    }

    @Test func allSpritesFitIntoOneTexture() throws {
        let emitters = Effect.library.flatMap(\.looks).flatMap(\.emitters)
        try Renderer().setEmitters(emitters)
    }
}
