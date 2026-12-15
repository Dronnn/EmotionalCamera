//
//  ParticleFieldTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Testing
@testable import EmotionalCamera

struct ParticleFieldTests {
    private let height = Renderer.height

    private func field(_ change: (inout Emitter) -> Void = { _ in }) -> ParticleField {
        var emitter = Emitter(sprites: ["a"], count: 60, seed: 4, depth: 0.1...0.4, size: 0.03...0.06, speed: 0.1...0.2)
        change(&emitter)
        return ParticleField(emitter, slices: emitter.sprites.indices.map(UInt32.init), height: height)
    }

    @Test func sameTimeGivesSameFrame() {
        let first = field().particles(at: 12.5), second = field().particles(at: 12.5)
        #expect(first.map(\.particle.center) == second.map(\.particle.center))
        #expect(first.map(\.particle.rotation) == second.map(\.particle.rotation))
    }

    @Test(arguments: [0.0, 1, 7.3, 60, 1800])
    func spritesCoverTheWholeFrame(time: Double) {
        let centers = field().particles(at: time).map(\.particle.center)
        for column in 0..<2 {
            for row in 0..<3 {
                let inCell = centers.filter {
                    Int(($0.x * 2).rounded(.down)) == column && Int(($0.y / height * 3).rounded(.down)) == row
                }
                #expect(!inCell.isEmpty, "Nothing in column \(column), row \(row)")
            }
        }
    }

    @Test func longClipsKeepSpritesNearTheFrame() {
        for time in stride(from: 0.0, to: 7200, by: 611) {
            for placed in field().particles(at: time) {
                #expect((-0.1...1.1).contains(placed.particle.center.x))
                #expect((-0.1...height + 0.1).contains(placed.particle.center.y))
            }
        }
    }

    @Test func movesDownOrUp() {
        let emitterDown = field(), emitterUp = field { $0.rises = true }
        func direction(_ field: ParticleField) -> Int {
            let before = field.particles(at: 1), after = field.particles(at: 1.05)
            return zip(before, after).reduce(0) { $0 + ($1.1.particle.center.y > $1.0.particle.center.y ? 1 : -1) }
        }
        #expect(direction(emitterDown) > 50)
        #expect(direction(emitterUp) < -50)
    }

    @Test func amountThinsOutEvenly() {
        let all = field().particles(at: 3).count, half = field().particles(at: 3, tuning: .init(amount: 0.5)).count
        #expect(all == 60)
        #expect((18...42).contains(half))
        #expect(field().particles(at: 3, tuning: .init(amount: 0)).isEmpty)
    }

    @Test func depthSwayCarriesSpritesPastTheSubject() {
        let field = field { $0.depth = 0.4...0.6; $0.depthSway = 0.6 }
        let sides = stride(from: 0.0, to: 30, by: 0.5).map { field.particles(at: $0)[0].depth < Emitter.subjectDepth }
        #expect(sides.contains(true))
        #expect(sides.contains(false))
    }

    @Test func fireworksOpenAndFade() {
        let field = field { $0.mechanic = .firework; $0.count = 4; $0.size = 0.5...0.6; $0.isLight = true }
        let early = field.particles(at: 0.05)[0].particle, open = field.particles(at: 0.7)[0].particle
        #expect(early.size.x < open.size.x)
        #expect(open.light == 1)
        #expect(field.particles(at: 1.9).contains { $0.particle.opacity < 0.2 })
    }

    @Test func amountWorksForFireworksAndGarlands() {
        let shells = field { $0.mechanic = .firework; $0.count = 24; $0.size = 0.5...0.6 }
        func shown(_ amount: Float) -> Int {
            stride(from: 0.0, to: 18, by: 0.25).reduce(0) { $0 + shells.particles(at: 18 + $1, tuning: .init(amount: amount)).count }
        }
        #expect(shown(0.3) < shown(1))
        let garland = field { $0.mechanic = .garland; $0.sprites = ["bulb", "wire"]; $0.count = 10 }
        #expect(garland.particles(at: 0, tuning: .init(amount: 0.5)).filter { $0.particle.slice == 0 }.count == 10)
    }

    @Test func sizeScalesSpritesWithoutMovingThem() {
        let normal = field().particles(at: 4), large = field().particles(at: 4, tuning: .init(amount: 1, size: 2))
        #expect(zip(normal, large).allSatisfy { abs($1.particle.size.y - 2 * $0.particle.size.y) < 0.0001 })
        #expect(normal.map(\.particle.center) == large.map(\.particle.center))
    }

    @Test func depthMovesEverythingBehindOrInFront() {
        let field = field { $0.depth = 0.05...1 }
        #expect(field.particles(at: 4, tuning: .init(amount: 1, depth: -1)).allSatisfy { $0.depth < Emitter.subjectDepth })
        #expect(field.particles(at: 4, tuning: .init(amount: 1, depth: 1)).allSatisfy { $0.depth >= Emitter.subjectDepth })
        let backdrop = self.field { $0.mechanic = .prop(x: 0.5, y: 1); $0.depth = 0...0 }
        #expect(backdrop.particles(at: 0, tuning: .init(size: 2, depth: 1))[0].depth == 0)
    }

    @Test func garlandHangsFromTheTop() {
        let field = field { $0.mechanic = .garland; $0.sprites = ["bulb", "wire"]; $0.count = 8 }
        let particles = field.particles(at: 2)
        #expect(particles.filter { $0.particle.slice == 0 }.count == 16)
        #expect(particles.allSatisfy { $0.particle.center.y < height / 2 })
    }
}
