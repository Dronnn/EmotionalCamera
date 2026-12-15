//
//  SoundBank.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

/// Short sounds of the effects, computed once. Mono, 48 kHz, peaks around 1.
nonisolated final class SoundBank: Sendable {
    static let rate = 48_000.0
    static let shared = SoundBank()

    let booms: [[Float]]
    let launch: [Float]
    let pops: [[Float]]
    let sizzle: [Float]
    let chimes: [[Float]]
    let glints: [[Float]]
    let rustles: [[Float]]
    let bells: [[Float]]
    let drops: [[Float]]
    let breeze: [[Float]]

    private init() {
        var random = SplitMix(state: 2026)
        func noise() -> Double { .random(in: -1...1, using: &random) }
        func sound(_ seconds: Double, _ value: (Double) -> Double) -> [Float] {
            (0..<Int(seconds * Self.rate)).map { Float(value(Double($0) / Self.rate)) }
        }

        booms = (0..<3).map { variant in
            var crack = 0.0, body = 0.0, rumble = 0.0
            let pitch = 54 + 7 * Double(variant)
            return sound(1.8) { t in
                let white = noise()
                crack += 0.35 * (white - crack)
                body += 0.02 * (white - body)
                rumble += 0.006 * (white - rumble)
                let tone = sin(2 * .pi * (pitch * t - 12 * t * t)) * exp(-t * 6) * 0.55
                return tanh(crack * exp(-t * 45) * 0.9 + body * exp(-t * 7) * 2.6 + rumble * exp(-t * 2.6) * 2.6 + tone)
            }
        }
        var air = 0.0, thump = 0.0, phase = 0.0
        launch = sound(0.8) { t in
            let white = noise(), x = t / 0.8
            thump += 0.05 * (white - thump)
            air += (0.25 + 0.3 * x) * (white - air)
            phase += (900 + 900 * x) / Self.rate
            let start = (sin(2 * .pi * (95 * t - 110 * t * t)) * 0.35 + thump * 1.2) * exp(-t * 16)
            return start + (air * 0.06 + sin(2 * .pi * phase) * 0.014) * sin(.pi * x)
        }
        pops = (0..<4).map { _ in
            var low = 0.0
            return sound(0.03) { t in
                let white = noise()
                low += 0.6 * (white - low)
                return (white - low * 0.6) * exp(-t * 220)
            }
        }
        var low = 0.0
        sizzle = sound(2.4) { t in
            let white = noise()
            low += 0.5 * (white - low)
            return (white - low) * exp(-t * 1.1) * (0.6 + 0.4 * sin(t * 40)) * min(1, t * 8)
        }
        // A pentatonic scale: any notes sound well together.
        chimes = [1046.5, 1174.7, 1318.5, 1568, 1760, 2093, 2349.3].map { pitch in
            sound(1.4) { t in
                let tone = sin(2 * .pi * pitch * t) * exp(-t * 4)
                    + 0.4 * sin(2 * .pi * pitch * 2.76 * t) * exp(-t * 8)
                    + 0.2 * sin(2 * .pi * pitch * 5.4 * t) * exp(-t * 16)
                return tone * 0.6 * min(1, t * 400)
            }
        }
        glints = [2093, 2349.3, 2637, 3136, 3520, 4186].map { pitch in
            sound(0.7) { t in
                (sin(2 * .pi * pitch * t) + 0.3 * sin(2 * .pi * pitch * 2.01 * t)) * exp(-t * 7) * 0.7 * min(1, t * 150)
            }
        }
        rustles = (0..<5).map { variant in
            var fast = 0.0, slow = 0.0
            let bright = 0.35 + 0.08 * Double(variant)
            return sound(0.22) { t in
                let white = noise(), x = t / 0.22
                fast += bright * (white - fast)
                slow += 0.1 * (white - slow)
                return (fast - slow) * sin(.pi * x) * sin(.pi * x) * (0.6 + 0.4 * sin(t * (180 + 40 * Double(variant)) * 2 * .pi))
            }
        }
        bells = [587.3, 784.0, 1174.7].map { pitch in
            sound(3.2) { t in
                let phase = 2 * Double.pi * pitch * t
                let body = sin(phase) * exp(-t * 2.1) + 0.46 * sin(phase * 2.71) * exp(-t * 3.4)
                let strike = 0.31 * sin(phase * 4.16) * exp(-t * 6) + 0.17 * sin(phase * 6.79) * exp(-t * 12)
                return (body + strike) * 0.52 * min(1, t * 800)
            }
        }
        drops = [460.0, 620, 790, 980].map { pitch in
            sound(0.19) { t in
                sin(2 * .pi * pitch * t * (1 + 2.3 * t)) * exp(-t * 29) * min(1, t * 300)
            }
        }
        breeze = (0..<3).map { _ in
            var air = 0.0
            return sound(1.6) { t in
                air += 0.075 * (noise() - air)
                return air * sin(.pi * t / 1.6)
            }
        }
    }
}
