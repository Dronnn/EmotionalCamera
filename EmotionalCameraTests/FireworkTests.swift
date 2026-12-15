//
//  FireworkTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreVideo
import Metal
import Testing
@testable import EmotionalCamera

struct FireworkTests {
    private let show = FireworkShow(kinds: FireworkKind.all, seed: 17)
    private let full = EffectTuning(amount: 1)

    @Test func everyKindComesOnceInALap() {
        let lap = Double(FireworkKind.all.count) * FireworkShow.interval
        let first = show.launches(in: 0..<lap - 0.01, tuning: full)
        #expect(first.count == FireworkKind.all.count)
        for kind in FireworkKind.all { #expect(first.contains { $0.kind == kind }) }
    }

    /// Sound is mixed in short pieces: together they must give the same launches.
    @Test func launchesDoNotDependOnTheRange() {
        let whole = show.launches(in: 0..<30, tuning: full)
        let pieces = (0..<1500).flatMap { show.launches(in: Double($0) / 50..<Double($0 + 1) / 50, tuning: full) }
        #expect(whole.map(\.seed) == pieces.map(\.seed))
    }

    @Test func fewShellsFlyAtOnce() {
        for time in stride(from: 0.0, to: 120, by: 0.37) {
            let shells = show.shells(at: time, tuning: full)
            #expect(shells.count <= 8)
            #expect(shells.reduce(0) { $0 + Int($1.kind.stars * $1.kind.segments) * ($1.kind.split > 0 ? 4 : 1) } < 7000)
        }
    }

    @Test func slidersChangeNumberAndSize() {
        #expect(show.launches(in: 0..<60, tuning: .init(amount: 0.3)).count < show.launches(in: 0..<60, tuning: full).count / 2)
        let normal = show.launches(in: 0..<6, tuning: full), large = show.launches(in: 0..<6, tuning: .init(amount: 1, size: 2))
        #expect(zip(normal, large).allSatisfy { abs($1.scale - 2 * $0.scale) < 0.001 })
    }

    /// Sparks really fly: light moves away from the centre instead of a picture growing.
    @Test(arguments: FireworkKind.all)
    func sparksFlyApart(kind: FireworkKind) throws {
        let renderer = try Renderer()
        try renderer.setEmitters([Emitter(mechanic: .show([kind]), seed: 3, depth: 0.1...0.1, size: 1...1, isLight: true)])
        renderer.tuning.amount = 1
        let shell = try #require(FireworkShow(kinds: [kind], seed: 3).launches(in: 0..<0.1, tuning: full).first)
        let black = try #require(renderer.texture(from: makeBuffer { _, _ in (0, 0, 0) }))

        func reach(_ age: Double) throws -> (pixels: Int, distance: Float) {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 540, height: 960, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .shared
            let target = try #require(renderer.device.makeTexture(descriptor: descriptor)), commands = try #require(renderer.queue.makeCommandBuffer())
            renderer.draw(frame: CVMetalTextureGetTexture(black)!, mask: nil, time: Double(shell.rise) + age, into: target, using: commands)
            commands.commit()
            commands.waitUntilCompleted()
            var bytes = [UInt8](repeating: 0, count: 540 * 960 * 4)
            target.getBytes(&bytes, bytesPerRow: 2160, from: MTLRegionMake2D(0, 0, 540, 960), mipmapLevel: 0)
            var pixels = 0, farthest: Float = 0
            for y in 0..<960 {
                for x in 0..<540 where max(bytes[(y * 540 + x) * 4], bytes[(y * 540 + x) * 4 + 2]) > 70 {
                    pixels += 1
                    let offset = SIMD2(Float(x) / 540, Float(y) / 540) - shell.burst
                    // Other shells rise at the same time.
                    let length = (offset * offset).sum().squareRoot()
                    if length < 0.6 { farthest = max(farthest, length) }
                }
            }
            return (pixels, farthest)
        }
        let young = try reach(0.3), open = try reach(0.55)
        #expect(open.pixels > 100)
        #expect(open.distance > young.distance)
    }
}
