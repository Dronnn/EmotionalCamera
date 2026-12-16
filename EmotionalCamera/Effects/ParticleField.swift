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
    var tint: UInt32 = 0xFFFFFF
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
        var speed: Float
        var phase: Float
        var tilt: Float
        var pace: Float
        var rank: Float
    }

    let emitter: Emitter
    let slices: [UInt32]
    let height: Float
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
        let kinds = emitter.hasGlow ? slices.dropLast() : slices[...]
        var seeds = (0..<emitter.count).map { index in
            // One sprite per cell keeps the whole frame covered.
            let cell = SIMD2(Float(index % columns), Float(index / columns))
            let jitter = SIMD2(Float.random(in: 0.1...0.9, using: &random), .random(in: 0.1...0.9, using: &random))
            let depth = Float.random(in: 0...1, using: &random)
            return Seed(
                slice: 0,
                origin: (cell + jitter) * SIMD2(1 / Float(columns), travel / Float(rows)),
                depth: depth,
                speed: lerp(emitter.speed.lowerBound, emitter.speed.upperBound, depth),
                phase: .random(in: 0...(2 * .pi), using: &random),
                tilt: .random(in: -1...1, using: &random),
                pace: .random(in: 0.75...1.25, using: &random),
                rank: .random(in: 0..<1, using: &random)
            )
        }
        // Thinning the field keeps a complete mix as long as there is room for one of each.
        if case .fall = emitter.mechanic, !kinds.isEmpty {
            seeds.sort { $0.rank < $1.rank }
            let offset = Int(emitter.seed % UInt64(kinds.count))
            for index in seeds.indices {
                seeds[index].slice = kinds[(index + offset) % kinds.count]
                seeds[index].rank = (Float(index) + seeds[index].rank) / Float(seeds.count)
                // Keep a second copy half a lap away while the first leaves the frame.
                if kinds.count > 1, index >= kinds.count, index < kinds.count * 2, emitter.drift == 0 {
                    let first = seeds[index - kinds.count]
                    seeds[index].origin.y = (first.origin.y + travel / 2).truncatingRemainder(dividingBy: travel)
                    seeds[index].speed = first.speed
                }
            }
        }
        self.seeds = seeds
    }

    func particles(at time: Double, tuning: EffectTuning = EffectTuning(amount: 1)) -> [PlacedParticle] {
        var result: [PlacedParticle] = []
        append(at: time, tuning: tuning, bell: nil, to: &result)
        return result
    }

    func append(at time: Double, tuning: EffectTuning, bell: Placement?, to result: inout [PlacedParticle]) {
        let seconds = Float(time)
        let shift = emitter.isBackdrop ? 0 : tuning.depth * 0.55
        let outset = SpriteStore.outset(blur: emitter.blur)
        func place(_ particle: Particle, _ depth: Float) {
            var particle = particle
            particle.opacity *= emitter.opacity
            if emitter.isLight { particle.light = 1 }
            particle.outset = outset
            result.append(PlacedParticle(particle: particle, depth: depth + shift, isFlat: emitter.isFlat,
                                         isVeil: emitter.isVeil, isLight: emitter.isLight))
        }
        func fixed(_ particle: Particle) { place(particle, emitter.depth.lowerBound) }
        switch emitter.mechanic {
        case .fall: fall(at: time, tuning: tuning, place)
        case .firework: firework(at: time, tuning: tuning, fixed)
        case .garland, .retro, .flags, .fir: garland(at: seconds, tuning: tuning, fixed)
        case .trees: trees(at: seconds, tuning: tuning, fixed)
        case .candles: candles(at: seconds, tuning: tuning, fixed)
        case .icicles:
            let size = 1.08 * tuning.size
            let count = Int((1 / size).rounded(.up))
            for index in 0..<count {
                let x = 0.5 + (Float(index) - Float(count - 1) / 2) * size * 0.96
                fixed(Particle(center: [x, size * 0.12], size: .init(repeating: size), slice: slices[0]))
            }
        case let .bell(kind):
            hang(kind, at: bell ?? Bell(at: 0).position(at: time), fixed)
        case .show: break
        case let .prop(x, y):
            let size = emitter.size.upperBound * (emitter.isBackdrop ? 1 : tuning.size)
            fixed(Particle(center: [x, y], size: .init(repeating: size), slice: slices[0]))
        }
    }

    private func fall(at time: Double, tuning: EffectTuning, _ place: (Particle, Float) -> Void) {
        let margin = emitter.size.upperBound
        let travel = Double(height + 2 * margin)
        let padding = slices.count > 1 ? emitter.sway : 0
        let spin = Float((Double(emitter.spin) * time).truncatingRemainder(dividingBy: 360))
        for seed in seeds {
            guard seed.rank < tuning.amount else { break }
            // Keep phases continuous across long takes, even at quarter speed.
            let phase = Double(seed.phase), elapsed = time * Double(seed.pace)
            let wave = Float(sin(phase + elapsed * 0.9))
            let speed = seed.speed
            let nearness = emitter.depthSway == 0 ? seed.depth : seed.depth + emitter.depthSway * Float(sin(phase * 2 + elapsed * 0.5))
            let size = max(0.004, lerp(emitter.size.lowerBound, emitter.size.upperBound, nearness)) * tuning.size

            let distance = Double(seed.origin.y) + Double(emitter.rises ? -speed : speed) * time
            let lap = (distance / travel).rounded(.down)
            let y = Float(distance - lap * travel) - margin
            // A new column on every lap, so the pattern does not repeat.
            let column = Double(seed.origin.x) + lap * 0.618_034
            var x = padding + Float(column - column.rounded(.down)) * (1 - 2 * padding) + emitter.sway * wave
            // At large sizes corners can still be visible when the seed wraps.
            var visibility = min(1, min(y + margin, height + margin - y) / (margin * 0.25))
            if emitter.drift != 0 {
                let span = Double(1 + 2 * margin)
                let offset = Double(seed.origin.x) + (time * Double(speed * emitter.drift) + Double(emitter.sway * wave)) / span
                x = Float((offset - offset.rounded(.down)) * span) - margin
                visibility = min(visibility, min(x + margin, 1 + margin - x) / (margin * 0.25))
            }

            let turn = emitter.flip == 0 ? 1 : Float(abs(cos(phase + elapsed * Double(emitter.flip) * 2 * .pi)))
            let depth = lerp(emitter.depth.lowerBound, emitter.depth.upperBound, nearness)
            let flutter = emitter.flip > 1 ? 0.18 * wave : 0
            let particle = Particle(
                center: [x, y + flutter * 0.18],
                size: [size * max(emitter.flipFloor, turn), size],
                rotation: (seed.tilt * emitter.tilt + spin * (seed.tilt < 0 ? -1 : 1)) * .pi / 180 + flutter,
                opacity: visibility * (emitter.isLight ? 0.66 + 0.34 * Float(sin(phase + elapsed * 3)) : 1),
                slice: seed.slice
            )
            place(particle, depth)
            if emitter.hasGlow, let glow = slices.last {
                place(Particle(center: [x, y + size * 0.18], size: .init(repeating: size * 1.2), opacity: visibility * (0.42 + 0.1 * wave), light: 1, slice: glow), depth)
            }
        }
    }

    private func firework(at time: Double, tuning: EffectTuning, _ place: (Particle) -> Void) {
        let interval = 0.75, life = 2.0
        let period = interval * Double(emitter.count)
        for index in seeds.indices where seeds[index].rank < tuning.amount {
            let clock = time - Double(index) * interval
            guard clock >= 0 else { continue }
            let lap = (clock / period).rounded(.down)
            let age = Float(clock - lap * period)
            guard age < Float(life) else { continue }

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
            place(particle)
        }
    }

    /// Moments when fireworks open, for the sound.
    func bursts(in range: Range<Double>, tuning: EffectTuning, _ visit: (Double, Int) -> Void) {
        let interval = 0.75
        let first = max(0, Int((range.lowerBound / interval).rounded(.up))), end = Int((range.upperBound / interval).rounded(.up))
        guard first < end else { return }
        for index in first..<end where seeds[index % emitter.count].rank < tuning.amount {
            visit(Double(index) * interval, index)
        }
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
