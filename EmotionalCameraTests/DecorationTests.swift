//
//  DecorationTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Testing
@testable import EmotionalCamera

struct DecorationTests {
    private func field(_ emitter: Emitter) -> ParticleField {
        ParticleField(emitter, slices: emitter.sprites.indices.map(UInt32.init), height: Renderer.height)
    }

    @Test(arguments: ["snow", "confetti_foil"])
    func mixturesCycleThroughEveryKind(id: String) throws {
        let effect = try #require(Effect.library.first { $0.id == id })
        for look in effect.looks {
            let expected = Set(look.emitters.flatMap(\.sprites))
            let fields = look.emitters.map(field)
            for time in stride(from: 0.0, to: 60, by: 0.5) {
                let shown = fields.flatMap { field in
                    field.particles(at: time, tuning: .init()).compactMap { value -> String? in
                        let point = value.particle.center
                        guard (0...1).contains(point.x), (0...Renderer.height).contains(point.y) else { return nil }
                        return field.emitter.sprites[Int(value.particle.slice)]
                    }
                }
                #expect(Set(shown) == expected)
            }
        }
    }

    @Test func treeLightsStayInsideTheBranches() throws {
        let tree = try #require(Effect.library.first { $0.id == "tree" })
        for look in tree.looks {
            let emitter = try #require(look.emitters.first)
            let particles = field(emitter).particles(at: 0)
            let trunks = particles.filter { $0.particle.slice == 0 }.map(\.particle)
            let lights = particles.filter { $0.particle.slice == 1 && $0.particle.size.x < 0.15 }
            #expect(trunks.count == 2)
            #expect(lights.count == emitter.count)
            #expect(Set(lights.map(\.particle.tint)).count > 2)
            #expect(particles.allSatisfy { $0.depth < Emitter.subjectDepth })
            for light in lights {
                #expect(trunks.contains { trunk in
                    let offset = (light.particle.center - trunk.center) / trunk.size.x
                    return abs(offset.x) <= (offset.y + 0.32) * 0.56 && offset.y < 0.41
                })
            }
        }
    }

    @Test func garlandMovesAndFirHasThreeBows() throws {
        let effect = try #require(Effect.library.first { $0.id == "fairy_lights" })
        let bulbs = field(effect.looks[0].emitters[0])
        #expect(bulbs.particles(at: 0).map(\.particle.opacity) != bulbs.particles(at: 0.2).map(\.particle.opacity))
        let flags = field(effect.looks[1].emitters[0])
        #expect(flags.particles(at: 0).map(\.particle.rotation) != flags.particles(at: 0.2).map(\.particle.rotation))
        let fir = effect.looks[2].emitters[0]
        let pieces = field(fir).particles(at: 1)
        #expect(pieces.filter { fir.sprites[Int($0.particle.slice)] == "fir_bow" }.count == 3)
        #expect(pieces.contains { $0.particle.slice == 0 && $0.particle.rotation < 0 })
        #expect(pieces.contains { $0.particle.slice == 0 && $0.particle.rotation > 0 })
    }
}
