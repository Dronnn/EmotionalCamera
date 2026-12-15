//
//  ParticleField.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import simd

/// One sprite as the shader reads it. The layout matches `Particle` in Shaders.metal.
nonisolated struct Particle: Sendable {
    var center: SIMD2<Float>
    var size: SIMD2<Float>
    var rotation: Float = 0
    var opacity: Float = 1
    /// The quad is larger than the sprite: its texture has a transparent border.
    var outset: Float = 1
    var light: Float = 0
    var slice: UInt32 = 0
}

nonisolated struct PlacedParticle: Sendable {
    var particle: Particle
    var depth: Float
    var isFlat: Bool
    var isVeil = false
    var isLight = false
}

/// Places the sprites of one emitter. The result depends only on the emitter and the time.
nonisolated struct ParticleField: Sendable {
    private struct Seed: Sendable {
        var slice: UInt32
        var origin: SIMD2<Float>
        var depth: Float
        var phase: Float
        var tilt: Float
        var pace: Float
        var rank: Float
    }

    let emitter: Emitter
    private let slices: [UInt32]
    private let height: Float
    private let seeds: [Seed]

    /// - Parameters:
    ///   - slices: texture index for every sprite of the emitter.
    ///   - height: frame height in frame widths.
    init(_ emitter: Emitter, slices: [UInt32], height: Float) {
        self.emitter = emitter
        self.slices = slices
        self.height = height

        var random = SplitMix(state: emitter.seed)
        let travel = height + 2 * emitter.size.upperBound
        let columns = max(1, Int((Float(emitter.count) / travel).squareRoot().rounded()))
        let rows = (emitter.count + columns - 1) / columns
        seeds = (0..<emitter.count).map { index in
            // One sprite per cell keeps the whole frame covered.
            let cell = SIMD2(Float(index % columns), Float(index / columns))
            let jitter = SIMD2(Float.random(in: 0.1...0.9, using: &random), .random(in: 0.1...0.9, using: &random))
            return Seed(
                slice: slices.randomElement(using: &random) ?? 0,
                origin: (cell + jitter) * SIMD2(1 / Float(columns), travel / Float(rows)),
                depth: .random(in: 0...1, using: &random),
                phase: .random(in: 0...(2 * .pi), using: &random),
                tilt: .random(in: -1...1, using: &random),
                pace: .random(in: 0.75...1.25, using: &random),
                rank: .random(in: 0..<1, using: &random)
            )
        }
    }

    func particles(at time: Double, tuning: EffectTuning = EffectTuning(amount: 1)) -> [PlacedParticle] {
        let placed: [PlacedParticle] = switch emitter.mechanic {
        case .fall: fall(at: time, tuning: tuning)
        case .firework: firework(at: time, tuning: tuning)
        case .garland: garland(at: time, tuning: tuning)
        case .show: []
        case let .prop(x, y):
            [place(Particle(center: [x, y], size: .init(repeating: emitter.size.upperBound * (emitter.isBackdrop ? 1 : tuning.size)), slice: slices[0]), depth: emitter.depth.lowerBound)]
        }
        guard tuning.depth != 0, !emitter.isBackdrop else { return placed }
        return placed.map { placed in
            var placed = placed
            placed.depth += tuning.depth * 0.55
            return placed
        }
    }

    private func place(_ particle: Particle, depth: Float) -> PlacedParticle {
        var particle = particle
        particle.opacity *= emitter.opacity
        particle.light = emitter.isLight ? 1 : 0
        particle.outset = SpriteStore.outset(blur: emitter.blur)
        return PlacedParticle(particle: particle, depth: depth, isFlat: emitter.isFlat, isVeil: emitter.isVeil, isLight: emitter.isLight)
    }

    private func fall(at time: Double, tuning: EffectTuning) -> [PlacedParticle] {
        // A sprite at double size still leaves the frame completely.
        let margin = emitter.size.upperBound
        let travel = Double(height + 2 * margin)
        return seeds.compactMap { seed -> PlacedParticle? in
            guard seed.rank < tuning.amount else { return nil }
            let seconds = Float(time.truncatingRemainder(dividingBy: 3600))
            let wave = sin(seed.phase + seconds * 0.9 * seed.pace)
            let speed = lerp(emitter.speed.lowerBound, emitter.speed.upperBound, seed.depth)
            let nearness = seed.depth + emitter.depthSway * sin(seed.phase * 2 + seconds * 0.5 * seed.pace)
            let size = max(0.004, lerp(emitter.size.lowerBound, emitter.size.upperBound, nearness)) * tuning.size

            let distance = Double(seed.origin.y) + Double(emitter.rises ? -speed : speed) * time
            let lap = (distance / travel).rounded(.down)
            let y = Float(distance - lap * travel) - margin
            // A new column on every lap, so the pattern does not repeat.
            let column = Double(seed.origin.x) + lap * 0.618_034
            let x = Float(column - column.rounded(.down)) + emitter.sway * wave

            let turn = emitter.flip == 0 ? 1 : abs(cos(seed.phase + seconds * emitter.flip * 2 * .pi * seed.pace))
            let particle = Particle(
                center: [x, y],
                size: [size * max(emitter.flipFloor, turn), size],
                rotation: (seed.tilt * emitter.tilt + emitter.spin * seconds * (seed.tilt < 0 ? -1 : 1)) * .pi / 180,
                slice: seed.slice
            )
            return place(particle, depth: lerp(emitter.depth.lowerBound, emitter.depth.upperBound, nearness))
        }
    }

    private func firework(at time: Double, tuning: EffectTuning) -> [PlacedParticle] {
        let interval = 0.75, life = 2.0
        let period = interval * Double(emitter.count)
        return (0..<emitter.count).filter { seeds[$0].rank < tuning.amount }.compactMap { index -> PlacedParticle? in
            let clock = time - Double(index) * interval
            guard clock >= 0 else { return nil }
            let lap = (clock / period).rounded(.down)
            let age = Float(clock - lap * period)
            guard age < Float(life) else { return nil }

            var random = SplitMix(state: emitter.seed &+ UInt64(index) &* 7919 &+ UInt64(lap) &* 104_729)
            let center = SIMD2(Float.random(in: 0.12...0.88, using: &random), .random(in: 0.12...(height * 0.6), using: &random))
            let full = Float.random(in: emitter.size, using: &random) * tuning.size
            let opening = 1 - pow(1 - min(1, age / 0.9), 3)
            let particle = Particle(
                center: center + [0, age * age * 0.012],
                size: .init(repeating: full * (0.12 + 0.88 * opening)),
                opacity: age < 1.1 ? 1 : max(0, 1 - (age - 1.1) / 0.9),
                slice: slices[Int.random(in: 0..<slices.count, using: &random)]
            )
            return place(particle, depth: emitter.depth.lowerBound)
        }
    }

    /// Moments when fireworks open, for the sound.
    func bursts(in range: Range<Double>, tuning: EffectTuning) -> [(time: Double, seed: UInt64)] {
        let interval = 0.75
        let first = max(0, Int((range.lowerBound / interval).rounded(.up))), end = Int((range.upperBound / interval).rounded(.up))
        guard first < end else { return [] }
        return (first..<end).filter { seeds[$0 % emitter.count].rank < tuning.amount }.map { (Double($0) * interval, UInt64($0)) }
    }

    /// The last sprite of the emitter is the wire, the others are lights.
    private func garland(at time: Double, tuning: EffectTuning) -> [PlacedParticle] {
        let strands: [[SIMD2<Float>]] = [
            [[-0.05, 0.17], [0.27, 0.58], [0.58, 0.16]],
            [[0.58, 0.16], [0.81, 0.53], [1.07, 0.19]],
        ]
        func point(_ strand: [SIMD2<Float>], _ t: Float) -> SIMD2<Float> {
            let u = 1 - t
            return u * u * strand[0] + 2 * u * t * strand[1] + t * t * strand[2]
        }
        var result: [PlacedParticle] = []
        let lights = slices.dropLast()
        for strand in strands {
            let steps = 28
            for step in 0..<steps {
                let a = point(strand, Float(step) / Float(steps)), b = point(strand, Float(step + 1) / Float(steps))
                let wire = Particle(center: (a + b) / 2, size: [distance(a, b) * 1.08, 0.005], rotation: atan2(b.y - a.y, b.x - a.x), slice: slices.last!)
                result.append(place(wire, depth: emitter.depth.lowerBound))
            }
            let count = max(1, Int((Float(emitter.count) * tuning.amount).rounded()))
            for index in 0..<count {
                let hook = point(strand, (Float(index) + 0.5) / Float(count))
                let size = emitter.size.upperBound * tuning.size
                let glow = 0.8 + 0.2 * sin(Float(time.truncatingRemainder(dividingBy: 3600)) * 2.2 + Float(index) * 1.9)
                let light = Particle(center: hook + [0, size * 0.4], size: .init(repeating: size), opacity: glow, slice: lights[index % lights.count])
                result.append(place(light, depth: emitter.depth.lowerBound))
            }
        }
        return result
    }
}

private nonisolated func lerp(_ a: Float, _ b: Float, _ t: Float) -> Float {
    a + (b - a) * t
}

/// SplitMix64: the same seed always gives the same sequence.
nonisolated struct SplitMix: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
