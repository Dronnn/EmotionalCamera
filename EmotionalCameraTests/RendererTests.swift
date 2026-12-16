//
//  RendererTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreVideo
import Metal
import Testing
@testable import EmotionalCamera

/// The frame is blue, the sprite is one large red heart in the middle, the subject is the left half.
struct RendererTests {
    private let left = (x: 0.42, y: 0.5), right = (x: 0.58, y: 0.5), corner = (x: 0.05, y: 0.05)

    private func render(_ emitters: [Emitter], withMask: Bool = true, window: Placement? = nil) throws -> (Double, Double) -> Pixel {
        let renderer = try Renderer()
        try renderer.setEmitters(emitters)
        let frame = try #require(renderer.texture(from: makeBuffer { _, _ in (0, 0, 200) }))
        let mask = try #require(renderer.texture(from: makeMask { x, _ in x < 0.5 }))

        let green = try #require(renderer.texture(from: makeBuffer { _, _ in (0, 200, 0) }))
        let second = window.map { Renderer.Window(picture: CVMetalTextureGetTexture(green)!, placement: $0) }

        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 270, height: 480, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
        let commands = try #require(renderer.queue.makeCommandBuffer())
        renderer.draw(frame: CVMetalTextureGetTexture(frame)!, mask: withMask ? CVMetalTextureGetTexture(mask) : nil,
                      time: 0, window: second, into: target, using: commands)
        commands.commit()
        commands.waitUntilCompleted()

        return { x, y in
            var pixel = [UInt8](repeating: 0, count: 4)
            target.getBytes(&pixel, bytesPerRow: 1080, from: MTLRegionMake2D(Int(x * 270), Int(y * 480), 1, 1), mipmapLevel: 0)
            return (pixel[2], pixel[1], pixel[0])
        }
    }

    private func heart(depth: Float, isFlat: Bool = false) -> Emitter {
        Emitter(mechanic: .prop(x: 0.5, y: Renderer.height / 2), sprites: ["flat_heart_red"], depth: depth...depth, size: 0.8...0.8, isFlat: isFlat)
    }

    private func isHeart(_ pixel: Pixel) -> Bool { pixel.red > 180 }
    private func isFrame(_ pixel: Pixel) -> Bool { pixel.blue > 180 && pixel.red < 40 }

    @Test func frameAloneIsUnchanged() throws {
        let pixel = try render([])
        #expect(isFrame(pixel(left.x, left.y)))
        #expect(isFrame(pixel(corner.x, corner.y)))
    }

    @Test func farSpritesPassBehindTheSubject() throws {
        let pixel = try render([heart(depth: 0.1)])
        #expect(isFrame(pixel(left.x, left.y)))
        #expect(isHeart(pixel(right.x, right.y)))
    }

    @Test func nearSpritesPassInFront() throws {
        let pixel = try render([heart(depth: 0.8)])
        #expect(isHeart(pixel(left.x, left.y)))
        #expect(isHeart(pixel(right.x, right.y)))
        #expect(isFrame(pixel(corner.x, corner.y)))
    }

    @Test func flatSpritesIgnoreTheSubject() throws {
        let pixel = try render([heart(depth: 0.1, isFlat: true)])
        #expect(isHeart(pixel(left.x, left.y)))
    }

    @Test func withoutMaskFarSpritesStayVisible() throws {
        let pixel = try render([heart(depth: 0.1)], withMask: false)
        #expect(isHeart(pixel(left.x, left.y)))
    }

    @Test func windowCoversTheSubjectButNotNearSprites() throws {
        let window = Placement(center: [0.42, Renderer.height / 2], width: 0.3)
        let alone = try render([], window: window)
        #expect(alone(left.x, left.y).green > 180)
        #expect(isFrame(alone(corner.x, corner.y)))
        // Rounded: the corner of the rectangle shows the main camera.
        #expect(isFrame(alone(0.42 - 0.148, 0.5 - 0.198 / Double(Renderer.height))))
        let withHeart = try render([heart(depth: 0.8)], window: window)
        #expect(isHeart(withHeart(left.x, left.y)))
    }

    @Test func windowTurns() throws {
        let window = Placement(center: [0.5, Renderer.height / 2], width: 0.3, rotation: .pi / 2)
        let pixel = try render([], window: window)
        #expect(pixel(0.33, 0.5).green > 180)
        #expect(isFrame(pixel(0.5, 0.5 + 0.19 / Double(Renderer.height))))
    }

    /// The dark veil must not draw a line around the subject.
    @Test func veilFadesOutAroundTheSubject() throws {
        let night = Emitter(mechanic: .prop(x: 0.5, y: 1), sprites: ["night"], depth: 0...0, size: 3...3, opacity: 0.55, isVeil: true)
        let pixel = try render([night])
        let row = (0..<270).map { Int(pixel((Double($0) + 0.5) / 270, 0.5).blue) }
        #expect(row[100] > 195, "The subject stays bright")
        #expect(row[134] > 190, "The outline stays bright too")
        #expect(row[265] < 120, "The background is dark")
        #expect(zip(row, row.dropFirst()).map { abs($0 - $1) }.max()! < 10, "No visible step")
    }

    /// Light behind the subject fades out towards it: the outline must not be visible as a line.
    @Test func lightFadesOutBeforeTheSubject() throws {
        var glow = heart(depth: 0.1)
        glow.isLight = true
        let pixel = try render([glow])
        #expect(pixel(right.x + 0.1, 0.5).red > 150)
        #expect(pixel(0.3, 0.5).red < 20)
        let row = (90..<190).map { Int(pixel((Double($0) + 0.5) / 270, 0.5).red) }
        #expect(zip(row, row.dropFirst()).map { abs($0 - $1) }.max()! < 25, "No visible step")
    }

    /// Dark hair on a light wall, the mask is much coarser than the picture and its edge is off by some pixels.
    @Test(arguments: [false, true]) func outlineFollowsThePicture(reuse: Bool) throws {
        let renderer = try Renderer()
        try renderer.setEmitters([Emitter(mechanic: .prop(x: 0.5, y: Renderer.height / 2), sprites: ["flat_heart_red"], depth: 0.1...0.1, size: 3...3)])
        let frame = try #require(renderer.texture(from: makeBuffer(width: 1080, height: 1920) { x, _ in x < 0.5 ? (0, 0, 60) : (0, 220, 220) }))
        let mask = try #require(renderer.texture(from: makeMask(width: 135, height: 240) { x, _ in x < 0.5 }))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 1080, height: 1920, mipmapped: false)
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .shared
        let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
        for index in 0...(reuse ? 1 : 0) {
            let commands = try #require(renderer.queue.makeCommandBuffer())
            renderer.draw(frame: CVMetalTextureGetTexture(frame)!, mask: CVMetalTextureGetTexture(mask)!,
                          time: Double(index) / 120, into: target, using: commands, repeated: index > 0, fast: reuse)
            commands.commit()
            commands.waitUntilCompleted()
            try #require(commands.status == .completed)
        }
        func red(_ x: Int) -> UInt8 {
            var pixel = [UInt8](repeating: 0, count: 4)
            target.getBytes(&pixel, bytesPerRow: 4320, from: MTLRegionMake2D(x, 960, 1, 1), mipmapLevel: 0)
            return pixel[2]
        }
        #expect(red(538) < 70, "Hair beyond the coarse mask still covers the heart")
        #expect(red(545) > 150, "The wall right next to it does not")
    }

    @Test func onlyFarSpritesNeedAMask() throws {
        let renderer = try Renderer()
        try renderer.setEmitters([heart(depth: 0.8), heart(depth: 0.1, isFlat: true)])
        #expect(!renderer.needsSubject)
        try renderer.setEmitters([heart(depth: 0.1)])
        #expect(renderer.needsSubject)
        renderer.tuning.depth = 1
        #expect(!renderer.needsSubject)
    }

    /// A sprite at the lens must fade out smoothly: no blocks and no cut edges.
    @Test func blurredSpritesHaveNoHardEdges() throws {
        var emitter = heart(depth: 1)
        emitter.blur = 0.05
        let pixel = try render([emitter])
        let row = (0..<270).map { Int(pixel((Double($0) + 0.5) / 270, 0.5).red) }
        let steps = zip(row, row.dropFirst()).map { abs($0 - $1) }
        #expect(row[135] > 200)
        #expect(steps.max()! < 20)
        let sharp = try render([heart(depth: 1)])
        let sharpRow = (0..<270).map { Int(sharp((Double($0) + 0.5) / 270, 0.5).red) }
        #expect(zip(sharpRow, sharpRow.dropFirst()).map { abs($0 - $1) }.max()! > 60)
    }

    @Test func unknownSpriteIsAnError() throws {
        let renderer = try Renderer()
        #expect(throws: RendererError.self) {
            try renderer.setEmitters([Emitter(sprites: ["no_such_sprite"], depth: 0...0, size: 1...1)])
        }
    }

    @Test func treesAreLoadedOnce() throws {
        let effect = try #require(Effect.library.first { $0.id == "tree" })
        let renderer = try Renderer(), emitters = effect.looks[0].emitters
        try renderer.setEmitters(emitters)
        let first = try #require(renderer.tree?.texture)
        try renderer.setEmitters(emitters + [Emitter(sprites: ["flat_heart_red"], depth: 0...0, size: 1...1)])
        #expect(renderer.tree?.texture === first)
        try renderer.setEmitters([])
        #expect(renderer.tree == nil)
    }
}
