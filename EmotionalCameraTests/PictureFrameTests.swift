//
//  PictureFrameTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import CoreVideo
import Foundation
import Metal
import simd
import Testing
@testable import EmotionalCamera

@MainActor
struct PictureFrameTests {
    private let museum = PictureFrame.library[0]

    @Test func sceneJustCoversEachOpening() {
        for frame in PictureFrame.library {
            #expect((1...3).contains(frame.looks.count))
            for look in frame.looks {
                let scene = look.scene, window = look.window
                #expect(scene.width == scene.height)
                #expect(scene.width == max(window.width, window.height))
                #expect(abs(scene.midX - window.midX) < 0.00001)
                #expect(abs(scene.midY - window.midY) < 0.00001)
                #expect(scene.insetBy(dx: -0.00001, dy: -0.00001).contains(window))
            }
        }
    }

    @Test func onlyOneFrameIsRemembered() async throws {
        let model = CameraModel()
        model.toggle(museum)
        #expect(model.look(of: museum) == 0)
        let phone = PictureFrame.library[1]
        model.choose(1, of: phone)
        #expect(model.look(of: museum) == nil)
        let context = model.context
        model.toggle(phone)
        #expect(model.frame == nil)
        model.restore(context)
        #expect(model.frame == phone.looks[1])
        let old = Data(#"{"selfie":true,"looks":[]}"#.utf8)
        model.restore(try JSONDecoder().decode(CameraIntent.AppContext.self, from: old))
        #expect(model.frame == nil)
        await waitForEngine(model)
    }

    @Test func bellFollowsTheFingersInsideTheFrame() async throws {
        let model = CameraModel()
        model.toggle(museum)
        model.choose(0, of: Effect.bell)
        let look = museum.looks[0]
        let start = look.picture(try #require(model.bell).placement)
        model.beginMoving(at: start.center)
        model.move(.init(translation: [-0.1, 0.5], scale: 0.5, anchor: start.center))
        model.endMoving()
        let moved = try #require(model.bell)
        let picture = look.picture(moved.placement)
        #expect(distance(picture.center, start.center + [-0.1, 0.5]) < 0.0001)
        #expect(abs(picture.width - start.width / 2) < 0.0001)
        _ = model.tap(at: moved.placement.center)
        #expect(!model.isBellSelected)
        _ = model.tap(at: model.bellPlacement(moved.position(at: CameraModel.now)).center)
        #expect(model.isBellSelected)
        await waitForEngine(model)
    }

    /// Red increases to the right and green increases towards the bottom.
    @Test func cornersAndStickerOnTheWall() async throws {
        let renderer = try Renderer()
        let look = museum.looks[0]
        renderer.border = try await SpriteLoader().border(look, width: 1080, height: 1920, queue: renderer.queue)
        let image = try #require(Sticker.library[0].image(look: 0))
        let heart = Placement(center: [0.5, 0.93 * Renderer.height], width: 0.16)
        renderer.setOverlay([OverlayLayer(key: .init(id: UUID(), version: 0), image: image, placement: heart)])
        let input = try #require(renderer.texture(from: makeBuffer { x, y in (UInt8(x * 255), UInt8(y * 255), 0) }))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 540, height: 960, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
        let commands = try #require(renderer.queue.makeCommandBuffer())
        renderer.draw(frame: try #require(CVMetalTextureGetTexture(input)), mask: nil, time: 0, into: target, using: commands)
        await withCheckedContinuation { done in
            commands.addCompletedHandler { _ in done.resume() }
            commands.commit()
        }

        func pixel(_ x: Double, _ y: Double) -> Pixel {
            var bytes = [UInt8](repeating: 0, count: 4)
            target.getBytes(&bytes, bytesPerRow: 4, from: MTLRegionMake2D(Int(x * 540), Int(y * 960), 1, 1), mipmapLevel: 0)
            return (bytes[2], bytes[1], bytes[0])
        }
        for x in [0.22, 0.78] {
            for y in [0.19, 0.76] {
                let color = pixel(x, y)
                #expect(abs(Double(color.red) / 255 - (x - look.window.minX) / look.window.width) < 0.015)
                #expect(abs(Double(color.green) / 255 - (y - look.window.minY) / look.window.height) < 0.015)
                #expect(color.blue == 0)
            }
        }
        let gold = pixel(0.12, 0.3)
        #expect(Int(gold.red) - Int(gold.blue) > 40)
        let sticker = pixel(0.5, 0.93)
        #expect(Int(sticker.red) - Int(sticker.green) > 60)
        let wall = pixel(0.9, 0.93)
        #expect(wall.green > wall.red && wall.red < 60)
    }
}
