//
//  OverlayTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import simd
import Testing
import UIKit
@testable import EmotionalCamera

@MainActor
struct OverlayTests {
    private let model = CameraModel()
    private let heart = Sticker.library[0], flake = Sticker.library[1]

    private func change(_ translation: SIMD2<Float> = .zero, scale: Float = 1, rotation: Float = 0, at anchor: SIMD2<Float>) -> GestureLayer.Change {
        GestureLayer.Change(translation: translation, scale: scale, rotation: rotation, anchor: anchor)
    }

    @Test func stickersHaveLooksThatExist() {
        #expect(Set(Sticker.library.map(\.id)).count == Sticker.library.count)
        for sticker in Sticker.library {
            #expect((1...3).contains(sticker.looks.count))
            for look in sticker.looks { #expect(PictureFile.image(look, side: 96) != nil, "Missing \(look)") }
        }
    }

    @Test func aTilePreparedTwiceIsTheSamePicture() async throws {
        let first = try #require(await PictureFile.tile("flake_fern", side: 288))
        #expect(await PictureFile.tile("flake_fern", side: 288) === first)
        #expect(max(first.size.width, first.size.height) * first.scale <= 289)
    }

    @Test func tapAddsAndRemovesASticker() {
        model.toggle(heart)
        #expect(model.look(of: heart) != nil)
        model.toggle(heart)
        #expect(model.items.isEmpty)
    }

    @Test func choosingALookAddsCopies() {
        model.add(heart, look: 0)
        model.add(heart, look: 2)
        #expect(model.items.count == 2)
        #expect(model.items[0].placement.center != model.items[1].placement.center)
    }

    @Test func gestureChangesOnlyTheTouchedItem() {
        model.add(heart, look: 0)
        model.add(flake, look: 0)
        let still = model.items[0], moved = model.items[1]
        let corner = moved.placement.center + [moved.placement.width * 0.45, 0]
        model.beginMoving(at: corner)
        model.move(change([0.1, 0.1], scale: 1.5, rotation: 0.4, at: moved.placement.center))
        model.endMoving()
        #expect(model.items[0].placement == still.placement)
        #expect(abs(model.items[1].placement.width - moved.placement.width * 1.5) < 0.0001)
        #expect(abs(model.items[1].placement.rotation - 0.4) < 0.0001)
        #expect(distance(model.items[1].placement.center, moved.placement.center + [0.1, 0.1]) < 0.0001)
    }

    @Test func touchedItemComesToTheFront() {
        model.add(heart, look: 0)
        let first = model.items[0]
        model.beginMoving(at: first.placement.center)
        model.move(change([-0.35, -0.5], at: first.placement.center))
        model.endMoving()
        model.add(flake, look: 0)
        model.beginMoving(at: model.items[0].placement.center)
        #expect(model.items.last?.id == first.id)
        #expect(model.selection == first.id)
    }

    @Test func captionIsAddedEditedAndRemoved() throws {
        var caption = Caption(text: "Люблю тебя")
        model.set(caption, isNew: true)
        let item = try #require(model.items.first)
        #expect(model.tap(at: item.placement.center) == caption)

        caption.text = "Люблю тебя очень"
        model.set(caption, isNew: false)
        #expect(model.items.count == 1)
        #expect(model.items[0].version == item.version + 1)
        #expect(model.items[0].placement.width > item.placement.width)

        caption.text = "  "
        model.set(caption, isNew: false)
        #expect(model.items.isEmpty)
    }

    @Test func emptyCaptionIsNotAdded() {
        model.set(Caption(text: " \n"), isNew: true)
        #expect(model.items.isEmpty)
    }

    @Test(arguments: CaptionFont.library.map(\.id))
    func fontsExistAndHaveCyrillicLetters(id: String) throws {
        let font = try #require(CaptionFont.library.first { $0.id == id }).uiFont(size: 20)
        #expect(font.fontName == id)
        var letters = Array("Ёлка Щётка ъыэюя".utf16), glyphs = [CGGlyph](repeating: 0, count: letters.count)
        #expect(CTFontGetGlyphsForCharacters(font, &letters, &glyphs, letters.count), "\(id) has no Cyrillic")
    }
}
