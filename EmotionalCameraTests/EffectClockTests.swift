//
//  EffectClockTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 16.12.2026.
//

import Testing
@testable import EmotionalCamera

struct EffectClockTests {
    private let field = ParticleField(
        Emitter(sprites: ["a"], count: 60, seed: 4, depth: 0.1...0.4, size: 0.03...0.06, speed: 0.1...0.2),
        slices: [0], height: Renderer.height
    )

    private func samePositions(_ first: [PlacedParticle], _ second: [PlacedParticle]) -> Bool {
        first.count == second.count && zip(first, second).allSatisfy { lhs, rhs in
            let a = lhs.particle.center, b = rhs.particle.center
            return abs(a.x - b.x) < 1e-5 && abs(a.y - b.y) < 1e-5
        }
    }

    @Test func defaultSpeedGivesTheSamePositionsAsBefore() {
        #expect(EffectTuning().speed == 1)
        #expect(EffectTuning.speeds == 0.25...2)
        let clock = EffectClock()
        #expect(clock.advance(to: 100, speed: 1) == 0)
        for step in 1...8 { clock.advance(to: 100 + Double(step) * 0.5, speed: 1) }
        #expect(clock.time == 4)
        #expect(samePositions(field.particles(at: clock.time), field.particles(at: 4)))
    }

    @Test func changingSpeedMidwayKeepsPositionsContinuous() {
        let clock = EffectClock()
        clock.advance(to: 50, speed: 1)
        clock.advance(to: 51.5, speed: 1)
        let before = field.particles(at: clock.time)
        clock.setSpeed(2)
        #expect(clock.time == 1.5)
        #expect(samePositions(field.particles(at: clock.time), before))
        clock.advance(to: 51.5 + 1.0 / 60, speed: 2)
        #expect(abs(clock.time - (1.5 + 2.0 / 60)) < 1e-9)
        #expect(samePositions(field.particles(at: clock.time), field.particles(at: 1.5 + 2.0 / 60)))
        clock.setSpeed(0.25)
        clock.advance(to: 51.5 + 1.0 / 60 + 0.4, speed: 0.25)
        #expect(abs(clock.time - (1.5 + 2.0 / 60 + 0.1)) < 1e-9)
    }
}

extension EffectClockTests {
    @Test func delayedFramesKeepTheirOriginalSpeedAndDroppedFramesKeepTheirDuration() {
        let clock = EffectClock()
        clock.advance(to: 100, speed: 1)
        clock.setSpeed(2, at: 100.05)
        #expect(abs(clock.advance(to: 100.025, speed: 2) - 0.025) < 1e-9)
        #expect(abs(clock.advance(to: 100.1, speed: 2) - 0.15) < 1e-9)
        clock.advance(to: 100.1, speed: 2)
        clock.advance(to: 100.09, speed: 2)
        #expect(abs(clock.advance(to: 100.15, speed: 2) - 0.25) < 1e-9)
        #expect(abs(clock.timeline.cameraTime(at: 0.15) - 100.1) < 1e-9)
    }

    @Test func changingSpeedDoesNotRestartSoundsAlreadyPlaying() {
        let clock = EffectClock()
        clock.advance(to: 100, speed: 1)
        let track = Soundtrack([Emitter(mechanic: .show([.peony]), depth: 0.1...0.1, size: 1...1)])
        func sound() -> [Float] {
            var samples = [Float](repeating: 0, count: 960)
            track.add(to: &samples, at: 100.2, rate: SoundBank.rate, tuning: .init(amount: 1, sound: 1), timeline: clock.timeline)
            return samples
        }
        let normal = sound()
        #expect(normal.contains { $0 != 0 })
        clock.setSpeed(2, at: 100.1)
        #expect(sound() == normal)
    }
}
