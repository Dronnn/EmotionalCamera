//
//  Firework.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import simd

/// How one kind of firework flies. Distances are in frame widths, times in seconds.
nonisolated struct FireworkKind: Sendable, Equatable {
    /// The raw values match the shader.
    enum Shape: UInt32, Sendable {
        case ball, palm, fan, ring, heart
    }

    var shape = Shape.ball
    var stars: UInt32
    var speed: Float
    /// How much the speed of the stars differs.
    var spread: Float = 0.12
    var drag: Float
    var gravity: Float
    var life: Float
    /// Length of the trail in seconds and the number of its pieces.
    var trail: Float
    var segments: UInt32
    var width: Float
    var from: SIMD3<Float>
    var to: SIMD3<Float>
    var glitters = false
    var blinks = false
    /// Stars end with small sparks.
    var crackles = false
    /// When every star splits into four, 0 for never.
    var split: Float = 0

    private static let gold = SIMD3<Float>(1, 0.72, 0.32), amber = SIMD3<Float>(1, 0.5, 0.16), silver = SIMD3<Float>(0.9, 0.95, 1)
    private static let pink = SIMD3<Float>(1, 0.42, 0.6), red = SIMD3<Float>(1, 0.22, 0.24), green = SIMD3<Float>(0.42, 1, 0.55)
    private static let blue = SIMD3<Float>(0.4, 0.62, 1), violet = SIMD3<Float>(0.78, 0.5, 1)

    static let peony = FireworkKind(stars: 130, speed: 0.95, drag: 2.3, gravity: 0.1, life: 1.7, trail: 0.07, segments: 2, width: 0.005, from: pink, to: red)
    static let chrysanthemum = FireworkKind(stars: 150, speed: 1, drag: 2.2, gravity: 0.12, life: 2, trail: 0.42, segments: 6, width: 0.0034, from: blue, to: silver)
    static let willow = FireworkKind(stars: 96, speed: 0.85, drag: 1.9, gravity: 0.3, life: 3.3, trail: 1.1, segments: 12, width: 0.0028, from: gold, to: amber, glitters: true)
    static let palm = FireworkKind(shape: .palm, stars: 22, speed: 0.95, drag: 1.7, gravity: 0.3, life: 2.3, trail: 0.75, segments: 12, width: 0.0085, from: gold, to: amber, glitters: true)
    static let crossette = FireworkKind(stars: 22, speed: 0.75, drag: 1.5, gravity: 0.1, life: 1.9, trail: 0.22, segments: 4, width: 0.0042, from: silver, to: violet, split: 0.6)
    static let ring = FireworkKind(shape: .ring, stars: 70, speed: 0.85, spread: 0, drag: 2, gravity: 0.1, life: 1.8, trail: 0.16, segments: 3, width: 0.005, from: violet, to: blue)
    static let strobe = FireworkKind(stars: 100, speed: 0.8, spread: 0.5, drag: 2.2, gravity: 0.07, life: 2.8, trail: 0, segments: 1, width: 0.0065, from: silver, to: silver, blinks: true)
    static let crackle = FireworkKind(stars: 60, speed: 0.8, spread: 0.3, drag: 2, gravity: 0.1, life: 2.2, trail: 0.2, segments: 6, width: 0.003, from: amber, to: gold, crackles: true)
    static let comets = FireworkKind(shape: .fan, stars: 9, speed: 1, spread: 0.4, drag: 1.1, gravity: 0.3, life: 2.2, trail: 0.9, segments: 16, width: 0.009, from: green, to: gold, glitters: true)
    static let heart = FireworkKind(shape: .heart, stars: 90, speed: 0.95, spread: 0, drag: 2.1, gravity: 0.06, life: 2.1, trail: 0.14, segments: 3, width: 0.0055, from: pink, to: red)

    static let all = [peony, chrysanthemum, willow, palm, crossette, ring, strobe, crackle, comets, heart]

    func coloured(_ from: SIMD3<Float>, _ to: SIMD3<Float>) -> FireworkKind {
        var kind = self
        (kind.from, kind.to) = (from, to)
        return kind
    }

    static let golden = [willow, chrysanthemum.coloured(gold, amber), palm, crackle, peony.coloured(gold, silver), comets.coloured(amber, gold)]
    static let love = [heart, peony, heart.coloured(red, pink), ring.coloured(pink, red), willow.coloured(pink, gold), chrysanthemum.coloured(pink, silver)]
}

/// One launch: the shell rises, bursts and fades.
nonisolated struct FireworkShell: Sendable {
    var kind: FireworkKind
    var seed: UInt32
    var burst: SIMD2<Float>
    /// Seconds from the launch to the burst.
    var rise: Float
    var scale: Float
    var launch: Double

    /// The same random number as in the shader: a spark and its crack happen together.
    func phase(ofStar star: UInt32) -> Float {
        var x = seed &* 0x9E37_79B1 ^ (star * 8 + 14) &* 0x85EB_CA77
        x ^= x >> 15
        x = x &* 0x2C1B_3C6D
        x ^= x >> 12
        x = x &* 0x297A_2D39
        x ^= x >> 15
        return Float(x) / 4_294_967_296
    }

    var end: Double { launch + Double(rise + kind.life + (kind.split > 0 ? 0.3 : 0)) }
}

/// Launches one shell after another. The picture and the sound take the same shells from here.
nonisolated struct FireworkShow: Sendable {
    static let interval = 0.6
    private static let longest = 5.0

    private let sequence: [FireworkKind]
    private let seed: UInt64

    init(kinds: [FireworkKind], seed: UInt64) {
        self.seed = seed
        sequence = (0..<16).flatMap { lap in
            var order = SplitMix(state: seed &+ UInt64(lap) &* 7919)
            return kinds.shuffled(using: &order)
        }
    }

    /// Shells launched in the range of time, in order.
    func launches(in range: Range<Double>, tuning: EffectTuning) -> [FireworkShell] {
        var result: [FireworkShell] = []
        forEachLaunch(in: range, tuning: tuning) { result.append($0) }
        return result
    }

    func forEachLaunch(in range: Range<Double>, tuning: EffectTuning, _ visit: (FireworkShell) -> Void) {
        let first = max(0, Int((range.lowerBound / Self.interval).rounded(.up))), end = Int((range.upperBound / Self.interval).rounded(.up))
        guard first < end else { return }
        for index in first..<end {
            if let shell = shell(index, tuning: tuning) { visit(shell) }
        }
    }

    /// Shells in the air.
    func shells(at time: Double, tuning: EffectTuning) -> [FireworkShell] {
        var result: [FireworkShell] = []
        forEachShell(at: time, tuning: tuning) { result.append($0) }
        return result
    }

    func forEachShell(at time: Double, tuning: EffectTuning, _ visit: (FireworkShell) -> Void) {
        forEachLaunch(in: (time - Self.longest)..<(time + 0.0001), tuning: tuning) {
            if $0.end > time { visit($0) }
        }
    }

    private func shell(_ index: Int, tuning: EffectTuning) -> FireworkShell? {
        var random = SplitMix(state: seed &+ UInt64(index) &* 104_729)
        // Every kind comes once before any comes again; the sides alternate, so the subject covers little.
        let kind = sequence[index % sequence.count]
        let rank = Float.random(in: 0..<1, using: &random)
        let side = index.isMultiple(of: 2) ? Float.random(in: 0.13...0.34, using: &random) : .random(in: 0.66...0.87, using: &random)
        let shell = FireworkShell(
            kind: kind,
            seed: UInt32(truncatingIfNeeded: random.next()),
            burst: [side, .random(in: 0.22...0.5, using: &random)],
            rise: .random(in: 0.75...0.95, using: &random),
            scale: .random(in: 0.95...1.25, using: &random) * tuning.size,
            launch: Double(index) * Self.interval
        )
        return rank < tuning.amount ? shell : nil
    }
}
