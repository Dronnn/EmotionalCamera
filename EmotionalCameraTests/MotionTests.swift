import CoreVideo
import Metal
import Testing
@testable import EmotionalCamera

struct MotionTests {
    @Test(arguments: Effect.library)
    func neighbouringFrames(effect: Effect) {
        for look in effect.looks {
            for emitter in look.emitters {
                if case .show = emitter.mechanic { continue } // Measured on the GPU below.
                let field = ParticleField(emitter, slices: emitter.sprites.indices.map(UInt32.init), height: Renderer.height)
                for speed in [0.25, 1.0, 2.0] {
                    let step = speed / 60
                    for start in [0.0, 3599.9] {
                        var previous = field.particles(at: start)
                        for frame in 1...240 {
                            let next = field.particles(at: start + Double(frame) * step)
                            guard continuous(previous, next, emitter, Float(step)) else {
                                Issue.record("Jump in \(look.cover), seed \(emitter.seed), frame \(frame), start \(start), speed \(speed)")
                                return
                            }
                            previous = next
                        }
                    }
                }
            }
        }
    }

    private func continuous(_ before: [PlacedParticle], _ after: [PlacedParticle], _ emitter: Emitter, _ dt: Float) -> Bool {
        if case .firework = emitter.mechanic {
            // A shell can enter or leave the array. Follow the survivors by their fixed horizontal position.
            return before.allSatisfy { old in
                guard let new = after.first(where: { $0.particle.center.x == old.particle.center.x }) else {
                    return old.particle.opacity < 0.05
                }
                return abs(new.particle.center.y - old.particle.center.y) <= 0.05 * dt + 0.00001
            }
        }
        guard before.count == after.count else { return false }
        for (old, new) in zip(before, after) {
            let a = old.particle.center, b = new.particle.center
            guard old.particle.slice == new.particle.slice, a.x.isFinite, a.y.isFinite, b.x.isFinite, b.y.isFinite else { return false }
            let bound = 1.1 * dt + 0.0001
            if case .fall = emitter.mechanic {
                if min(a.y, b.y) < 0 && max(a.y, b.y) > Renderer.height { continue }
                let dy = emitter.rises ? a.y - b.y : b.y - a.y
                if emitter.flip <= 1 && !emitter.hasGlow {
                    guard dy >= emitter.speed.lowerBound * dt - 0.00001,
                          dy <= emitter.speed.upperBound * dt + 0.00001 else { return false }
                }
                if emitter.drift != 0 && min(a.x, b.x) < 0 && max(a.x, b.x) > 1 { continue }
            }
            guard abs(a.x - b.x) <= bound, abs(a.y - b.y) <= bound else { return false }
        }
        return true
    }

    @Test func rocketHeadsMoveContinuouslyInEveryShow() throws {
        let effect = try #require(Effect.library.first { $0.id == "firework_show" })
        let renderer = try Renderer()
        renderer.tuning.amount = 1
        let black = try makeBuffer { _, _ in (0, 0, 0) }
        let source = try #require(renderer.texture(from: black))
        let frame = try #require(CVMetalTextureGetTexture(source))
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 270, height: 480, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        let target = try #require(renderer.device.makeTexture(descriptor: descriptor))
        var pixels = [UInt32](repeating: 0, count: 270 * 480)
        func top(_ time: Double) throws -> Int {
            let commands = try #require(renderer.queue.makeCommandBuffer())
            renderer.draw(frame: frame, mask: nil, time: time, into: target, using: commands)
            commands.commit()
            commands.waitUntilCompleted()
            target.getBytes(&pixels, bytesPerRow: 270 * 4, from: MTLRegionMake2D(0, 0, 270, 480), mipmapLevel: 0)
            let index = try #require(pixels.firstIndex { ($0 & 0x00FFFFFF) != 0 })
            return index / 270
        }
        defer { withExtendedLifetime((black, source)) {} }
        for look in effect.looks {
            try renderer.setEmitters(look.emitters.filter { if case .show = $0.mechanic { true } else { false } })
            var y = try top(0.2)
            for i in 13...24 {
                let next = try top(Double(i) / 60)
                #expect((1...22).contains(y - next))
                y = next
            }
        }
    }
}
