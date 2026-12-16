import Testing
@testable import EmotionalCamera

struct PreviewTests {
    @Test(arguments: [60, 120])
    func motionFollowsPresentationEvenWhenCameraPhaseDrifts(hz: Int) {
        let clock = EffectClock()
        let start = 12_345.0
        clock.advance(to: start, speed: 1)
        var camera = start
        var previous = 0.0
        var error = 0.0
        for step in 1...60 * hz {
            let target = start + EffectClock.screenDelay + Double(step) / Double(hz)
            // A 0.08 Hz difference sweeps a full camera period every 12.5 s.
            while camera + 1 / 59.92 <= target {
                camera += 1 / 59.92
                clock.advance(to: camera, speed: 1)
            }
            let time = clock.timeline.previewTime(at: target, after: previous)
            error = max(error, abs(time - previous - 1 / Double(hz)))
            previous = time
        }
        #expect(error < 1e-9)
        #expect(abs(previous - 60) < 1e-9)
    }

    @Test func switchingRatesAndChangingSpeedDoesNotRewind() {
        let clock = EffectClock()
        clock.advance(to: 100, speed: 1)
        clock.setSpeed(2, at: 100.025)
        let timeline = clock.timeline
        var previous = 0.0
        for (tick, expected) in [(2, 2), (3, 3), (4, 5), (3, 5), (4, 5), (6, 9), (8, 13)] {
            let target = 100 + EffectClock.screenDelay + Double(tick) / 120
            let time = timeline.previewTime(at: target, after: previous)
            #expect(abs(time - Double(expected) / 120) < 1e-9)
            previous = time
        }
        #expect(clock.time == 0) // Display sampling never advances the writer.
    }

    @Test(arguments: [60, 120])
    func balloonsRiseSmoothlyForAMinute(hz: Int) throws {
        // All three looks share the same seeds and geometry. Track all 19 sprites, including
        // the ones hidden by the default amount slider, in 1080p pixels.
        let look = try #require(Effect.balloons.looks.first)
        let fields = look.emitters.map { ParticleField($0, slices: [0, 1], height: Renderer.height) }
        func sample(_ frame: Int) -> [PlacedParticle] {
            fields.flatMap { $0.particles(at: Double(frame) / Double(hz)) }
        }
        var previous = sample(0)
        #expect(previous.count == 19)
        var velocity = [SIMD2<Double>?](repeating: nil, count: previous.count)
        var maxDX = 0.0, maxDY = 0.0
        for step in 1...60 * hz {
            let current = sample(step)
            for i in previous.indices {
                let a = previous[i].particle, b = current[i].particle
                guard previous[i].depth == current[i].depth, a.rotation == b.rotation,
                      a.size == b.size, a.slice == b.slice else {
                    Issue.record("Balloon \(i) changed depth, rotation, size or texture at \(step)")
                    return
                }
                if a.center.y < 0 && b.center.y > Renderer.height {
                    velocity[i] = nil // A new lap, entirely outside the picture.
                    continue
                }
                let delta = (SIMD2<Double>(b.center) - SIMD2<Double>(a.center)) * Double(Renderer.width)
                guard (65...184).contains(-delta.y * Double(hz)), abs(delta.x) * Double(hz) < 67 else {
                    Issue.record("Unexpected step \(delta) for balloon \(i) at \(step)")
                    return
                }
                if let last = velocity[i] {
                    maxDX = max(maxDX, abs(delta.x - last.x))
                    maxDY = max(maxDY, abs(delta.y - last.y))
                }
                velocity[i] = delta
            }
            previous = current
        }
        // x = base + 0.055 sin(phase + 0.9 pace t), pace <= 1.25. Allow Float rounding.
        #expect(maxDX <= 1080 * 0.055 * 1.125 * 1.125 / Double(hz * hz) + 0.0005)
        #expect(maxDY < 0.0005)
    }
}
