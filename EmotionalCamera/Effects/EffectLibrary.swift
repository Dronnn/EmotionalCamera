//
//  EffectLibrary.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

nonisolated extension Effect {
    static let library: [Effect] = [glassHearts, foilConfetti, snow, fairyLights, fireworks, fireworkShow, flatHearts]

    private static let glassHearts = Effect(id: "hearts_glass", title: "Glass Hearts", looks: [
        hearts(["heart_glass_front", "heart_glass_side", "heart_iridescent", "heart_pearl", "heart_lilac", "heart_deep"], cover: "heart_glass_front"),
        hearts(["heart_pearl", "heart_lilac", "heart_iridescent"], cover: "heart_iridescent"),
        hearts(["heart_deep", "heart_glass_side", "heart_glass_front"], cover: "heart_deep"),
    ])

    private static func hearts(_ sprites: [String], cover: String) -> Look {
        let far = Emitter(sprites: sprites, count: 30, seed: 7, depth: 0.05...0.4, size: 0.045...0.09, speed: 0.09...0.14, sway: 0.03, spin: 14, flip: 0.08, flipFloor: 0.55, tilt: 25, sound: .chimes)
        let middle = Emitter(sprites: sprites, count: 6, seed: 8, depth: 0.4...0.6, depthSway: 0.6, size: 0.09...0.13, speed: 0.14...0.17, sway: 0.05, spin: 14, flip: 0.08, flipFloor: 0.55, tilt: 25)
        let near = Emitter(sprites: sprites, count: 10, seed: 9, depth: 0.6...0.8, size: 0.1...0.16, speed: 0.2...0.26, sway: 0.04, spin: 18, flip: 0.08, flipFloor: 0.55, tilt: 25)
        let lens = Emitter(sprites: sprites, count: 2, seed: 10, depth: 0.95...1, size: 0.36...0.44, speed: 0.32...0.36, sway: 0.03, spin: 10, tilt: 20, blur: 0.05, opacity: 0.92)
        return Look(cover: cover, emitters: [far, middle, near, lens])
    }

    private static let foilConfetti = Effect(id: "confetti_foil", title: "Champagne Confetti", looks: [
        confetti(["foil_gold", "foil_silver", "foil_blush", "foil_gold_edge"], ribbons: ["ribbon_gold", "ribbon_blush"], cover: "foil_gold"),
        confetti(["foil_gold", "foil_gold_edge"], ribbons: ["ribbon_gold"], cover: "ribbon_gold"),
        confetti(["foil_blush", "foil_silver"], ribbons: ["ribbon_blush"], cover: "foil_blush"),
    ])

    private static func confetti(_ foil: [String], ribbons: [String], cover: String) -> Look {
        Look(cover: cover, emitters: [
            Emitter(sprites: foil, count: 70, seed: 21, depth: 0.05...0.45, size: 0.025...0.05, speed: 0.18...0.26, sway: 0.04, spin: 120, flip: 0.5, sound: .rustle),
            Emitter(sprites: ribbons, count: 6, seed: 22, depth: 0.2...0.45, size: 0.1...0.14, speed: 0.15...0.18, sway: 0.04, spin: 24, tilt: 60),
            Emitter(sprites: foil, count: 26, seed: 23, depth: 0.55...0.85, size: 0.055...0.095, speed: 0.3...0.38, sway: 0.05, spin: 140, flip: 0.5),
            Emitter(sprites: ribbons, count: 4, seed: 24, depth: 0.6...0.8, size: 0.17...0.22, speed: 0.24...0.28, sway: 0.04, spin: 24, tilt: 60),
            Emitter(sprites: foil, count: 3, seed: 25, depth: 0.95...1, size: 0.24...0.3, speed: 0.5...0.6, spin: 60, flip: 0.3, blur: 0.05, opacity: 0.9),
        ])
    }

    private static let snow = Effect(id: "snow", title: "Snow Globe", looks: [
        snowfall(["flake_1", "flake_2", "flake_3"], cover: "flake_1"),
        snowfall(["snow_grain"], cover: "snow_grain"),
        snowfall(["snow_clump", "snow_grain"], cover: "snow_clump"),
    ])

    private static func snowfall(_ flakes: [String], cover: String) -> Look {
        Look(cover: cover, emitters: [
            Emitter(sprites: ["snow_grain"], count: 110, seed: 5, depth: 0.02...0.45, size: 0.008...0.018, speed: 0.09...0.14, sway: 0.02, sound: .glints),
            Emitter(sprites: flakes, count: 18, seed: 6, depth: 0.2...0.45, size: 0.025...0.045, speed: 0.1...0.13, sway: 0.03, spin: 20),
            Emitter(sprites: ["snow_grain"], count: 16, seed: 11, depth: 0.55...0.8, size: 0.018...0.026, speed: 0.19...0.24, sway: 0.04),
            Emitter(sprites: flakes, count: 14, seed: 12, depth: 0.6...0.85, size: 0.045...0.08, speed: 0.18...0.24, sway: 0.04, spin: 26),
            Emitter(sprites: ["snow_clump"], count: 3, seed: 13, depth: 0.95...1, size: 0.16...0.24, speed: 0.34...0.42, blur: 0.05, opacity: 0.85),
        ])
    }

    private static let fairyLights = Effect(id: "fairy_lights", title: "Fairy Lights", looks: [
        lights(["bulb"], size: 0.085, cover: "bulb"),
        lights(["bulb", "ornament_gold", "bulb", "ornament_blush"], size: 0.1, cover: "ornament_gold"),
        lights(["bulb", "sprig_bell"], size: 0.1, cover: "sprig_bell"),
    ])

    private static func lights(_ sprites: [String], size: Float, cover: String) -> Look {
        Look(cover: cover, emitters: [Emitter(mechanic: .garland, sprites: sprites + ["wire"], count: 11, depth: 0.1...0.1, size: size...size, sound: .glints)])
    }

    private static let fireworks = Effect(id: "fireworks", title: "Midnight Fireworks", looks: [
        salute(["firework_gold", "firework_silver", "firework_blush", "firework_falling"], cover: "firework_gold"),
        salute(["firework_gold", "firework_falling"], cover: "firework_falling"),
        salute(["firework_silver", "firework_blush"], cover: "firework_blush"),
    ])

    private static func salute(_ sprites: [String], cover: String) -> Look {
        Look(cover: cover, emitters: [
            Emitter(mechanic: .prop(x: 0.5, y: 1), sprites: ["night"], depth: 0...0, size: 3...3, opacity: 0.55, isVeil: true),
            Emitter(mechanic: .firework, sprites: sprites, count: 8, seed: 3, depth: 0.1...0.1, size: 0.55...0.8, isLight: true),
        ])
    }

    private static let fireworkShow = Effect(id: "firework_show", title: "Fireworks Show", looks: [
        show(FireworkKind.all, cover: "show_mix"),
        show(FireworkKind.golden, cover: "show_golden"),
        show(FireworkKind.love, cover: "show_love"),
    ])

    private static func show(_ kinds: [FireworkKind], cover: String) -> Look {
        Look(cover: cover, emitters: [
            Emitter(mechanic: .prop(x: 0.5, y: 1), sprites: ["night"], depth: 0...0, size: 3...3, opacity: 0.55, isVeil: true),
            Emitter(mechanic: .show(kinds), seed: 17, depth: 0.1...0.1, size: 1...1, isLight: true),
        ])
    }

    private static let flatHearts = Effect(id: "flat_hearts", title: "Flat Hearts", looks: [
        flat(["flat_heart_blush", "flat_heart_ivory", "flat_heart_rose", "flat_heart_pink"], cover: "flat_heart_rose"),
        flat(["flat_heart_red"], cover: "flat_heart_red"),
        flat(["flat_heart_ivory", "flat_heart_pink"], cover: "flat_heart_pink"),
    ])

    private static func flat(_ sprites: [String], cover: String) -> Look {
        Look(cover: cover, emitters: [
            Emitter(sprites: sprites, count: 48, seed: 13, depth: 1...1, size: 0.035...0.1, speed: 0.13...0.2, rises: true, sway: 0.04, tilt: 18, isFlat: true, sound: .rustle),
        ])
    }
}
