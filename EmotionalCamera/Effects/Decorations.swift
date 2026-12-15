//
//  Decorations.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import simd

nonisolated extension ParticleField {
    func garland(at time: Float, tuning: EffectTuning, _ place: (Particle) -> Void) {
        let count = max(1, Int((Float(emitter.count) * tuning.amount).rounded()))
        let size = emitter.size.upperBound * tuning.size
        let retro = if case .retro = emitter.mechanic { true } else { false }
        let fir = if case .fir = emitter.mechanic { true } else { false }
        let strands = retro ? 1 : 2
        for strand in 0..<strands {
            let start: Float = strand == 0 ? -0.02 : 0.55
            let end: Float = strand == strands - 1 ? 1.02 : 0.55
            func point(_ t: Float) -> SIMD2<Float> {
                [start + (end - start) * t, 0.115 + 0.82 * t * (1 - t)]
            }
            let steps = fir ? 9 : 28
            for step in 0..<steps {
                let a = point(Float(step) / Float(steps)), b = point(Float(step + 1) / Float(steps))
                let span = fir ? SIMD2<Float>(repeating: 0.185) : SIMD2(distance(a, b) * 1.08, 0.005)
                place(Particle(center: (a + b) / 2, size: span, rotation: atan2(b.y - a.y, b.x - a.x), slice: fir ? slices[0] : slices[slices.count - 1]))
            }
            for index in 0..<count {
                let t = (Float(index) + 0.5) / Float(count)
                let hook = point(t)
                let number = index + strand * count
                let pulse = sin(time * 2.2 + Float(number) * 1.9)
                let slice = slices[number % (slices.count - 1)]
                switch emitter.mechanic {
                case .flags:
                    let wave = sin(time * 2.6 - hook.x * 9)
                    let angle = atan2(0.82 * (1 - 2 * t), end - start) + 0.16 * wave
                    let center = hook + SIMD2(-sin(angle), cos(angle)) * (size * 0.38)
                    place(Particle(center: center, size: [size * (0.93 + 0.07 * wave), size], rotation: angle, slice: slice))
                case .retro:
                    let step = time * 5 - Float(index)
                    let phase = step - Float(count) * (step / Float(count)).rounded(.down)
                    let glow = max(0, 1 - abs(phase - 1))
                    place(Particle(center: hook + [0, size * 0.32], size: .init(repeating: size), opacity: 0.47 + 0.53 * glow, light: glow * 0.45, slice: slice))
                case .fir:
                    place(Particle(center: hook + [0, size * 0.5], size: .init(repeating: size), slice: slices[1 + number % 3]))
                default:
                    place(Particle(center: hook + [0, size * 0.4], size: .init(repeating: size), opacity: 0.8 + 0.2 * pulse, slice: slice))
                }
            }
            if fir {
                for index in 1..<(count * 2) {
                    let t = Float(index) / Float(count * 2)
                    let glow = 0.68 + 0.32 * sin(time * 3 + Float(index) * 2.3)
                    place(Particle(center: point(t), size: .init(repeating: size * 0.69), opacity: glow, light: 1, slice: slices[4]))
                }
            }
        }
        if fir {
            for index in 0...2 {
                let x: Float = index == 1 ? 0.55 : index == 0 ? 0.015 : 0.985
                place(Particle(center: [x, index == 1 ? 0.126 : 0.175], size: .init(repeating: size * 1.85), slice: slices[5]))
            }
        }
    }

    private static let colors: [UInt32] = [0xFFFFFF, 0xFF5473, 0xFFFFFF, 0x57FFAB, 0xFFFFFF, 0x74ABFF]

    /// Horizontal centres and heights of the trees. A person in the middle does not cover both.
    func trees(tuning: EffectTuning) -> [(x: Float, height: Float)] {
        let size = min(1.7, emitter.size.upperBound * tuning.size)
        return [(0.08, size * 0.74), (0.9, size)]
    }

    /// Lights and the glow of the stars. The trees themselves are drawn under them.
    func trees(at time: Float, tuning: EffectTuning, _ place: (Particle) -> Void) {
        let count = max(2, Int(Float(emitter.count) * tuning.amount))
        for (index, tree) in trees(tuning: tuning).enumerated() {
            let time = time + Float(index) * 1.7
            let lights = index == 0 ? count * 2 / 5 : count - count * 2 / 5
            func point(_ x: Float, _ y: Float) -> SIMD2<Float> {
                [tree.x + x * tree.height, height + (y - 1) * tree.height]
            }
            for light in 0..<lights {
                // More room for lights on the wider branches at the foot.
                let level = ((Float(light) + 0.5) / Float(lights)).squareRoot()
                let u = Float(light) * 0.618034
                let x = (u - u.rounded(.down) - 0.5) * 0.58 * level
                let y = 0.16 + level * 0.72
                let wave = sin(time * 4 - level * 16 + x * 7)
                let glow = 0.5 + 0.35 * wave + 0.15 * sin(time * 7 + u * 5)
                place(Particle(center: point(x, y), size: .init(repeating: tree.height * 0.036), opacity: glow, light: 1,
                               slice: slices[0], tint: Self.colors[light % Self.colors.count]))
            }
            place(Particle(center: point(0, 0.061), size: .init(repeating: tree.height * 0.22), opacity: 0.3 + 0.15 * sin(time * 3), light: 1, slice: slices[0]))
        }
    }

    func candles(at time: Float, tuning: EffectTuning, _ place: (Particle) -> Void) {
        let count = max(2, Int(6 * tuning.amount))
        for index in 0..<count {
            let x = 0.08 + 0.84 * Float(index) / Float(count - 1)
            let size = emitter.size.upperBound * tuning.size * (index.isMultiple(of: 2) ? 1 : 0.72)
            let center = SIMD2(x, height - size * 0.44)
            let glow = 0.3 + 0.08 * sin(time * 9 + x * 23) + 0.05 * sin(time * 16 + x)
            place(Particle(center: center, size: .init(repeating: size), slice: slices[0]))
            place(Particle(center: center - [0, size * 0.17], size: .init(repeating: size * 0.57), opacity: glow, light: 1, slice: slices[1]))
        }
    }

    func hang(_ kind: Bell.Kind, at bell: Placement, _ place: (Particle) -> Void) {
        let c = cos(bell.rotation), s = sin(bell.rotation)
        func point(_ x: Float, _ y: Float) -> SIMD2<Float> {
            bell.center + SIMD2(x * c - y * s, x * s + y * c) * bell.width
        }
        func cord(_ a: SIMD2<Float>, _ b: SIMD2<Float>) {
            place(Particle(center: (a + b) / 2, size: [distance(a, b), bell.width * 0.018],
                           rotation: atan2(b.y - a.y, b.x - a.x), slice: slices[slices.count - 1]))
        }
        func sprite(_ index: Int, _ center: SIMD2<Float>, _ size: Float) {
            place(Particle(center: center, size: .init(repeating: bell.width * size), rotation: bell.rotation, slice: slices[index]))
        }
        let hook = point(0, -0.32)
        cord([hook.x, 0], hook)
        switch kind {
        case .gold, .silver:
            sprite(0, bell.center, 1)
            if kind == .gold { sprite(1, hook, 0.85) }
            sprite(slices.count - 2, hook, 0.49)
        case .sleigh:
            cord(hook, point(-0.25, -0.1))
            cord(hook, point(0.25, -0.1))
            cord(hook, point(0, 0.22))
            sprite(0, point(-0.25, -0.1), 0.6)
            sprite(0, point(0.25, -0.1), 0.6)
            sprite(0, point(0, 0.22), 0.65)
        }
    }
}
