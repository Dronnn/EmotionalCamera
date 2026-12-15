//
//  EffectLibrary.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

nonisolated extension Effect {
    static let library: [Effect] = [
        glassHearts, foilConfetti, snow, bell, tree, fairyLights, fireworks, fireworkShow,
        ornaments, icicles, candyCanes, candles, lanterns, shootingStars,
        flatHearts, paperHearts, roses, candy, teddyBears, pearls,
        clover, eggs, tulips, sakura, flowers, butterflies, feathers,
        fireflies, bubbles, seaBubbles, paperPlanes, balloons,
        leaves, harvest, halloween, coins, medals, stars,
    ]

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
        confetti([
            "foil_gold", "foil_circle_silver", "foil_diamond_blush", "foil_square_gold", "foil_strip_silver",
            "foil_blush", "foil_circle_gold", "foil_diamond_silver", "foil_square_blush", "foil_strip_gold",
            "foil_silver", "foil_circle_blush", "foil_diamond_gold", "foil_square_silver", "foil_strip_blush",
            "foil_gold_edge", "foil_bent_blush", "foil_bent_gold", "foil_heart_blush", "foil_star_silver",
            "foil_heart_gold", "foil_star_blush", "foil_star_gold",
        ], ribbons: ["ribbon_gold", "foil_curl_blush", "foil_wave_silver", "foil_serp_gold", "ribbon_blush", "foil_curl_gold"]),
        confetti([
            "paper_star_orange", "paper_square_green", "paper_circle_blue", "paper_strip_red", "paper_moon_blue",
            "paper_triangle_green", "paper_bent_violet", "paper_circle_orange", "paper_strip_blue", "paper_star_violet",
            "paper_triangle_red", "paper_square_violet",
        ], ribbons: ["paper_curl_green", "paper_wave_red", "paper_serp_orange", "paper_curl_violet", "paper_wave_blue"]),
        confetti([
            "foil_heart_red", "foil_star_gold", "foil_heart_violet", "foil_star_blush", "foil_heart_gold",
            "foil_star_silver", "foil_heart_blush",
        ]),
    ])

    private static func confetti(_ foil: [String], ribbons: [String] = []) -> Look {
        var emitters = [
            Emitter(sprites: foil, count: 80, seed: 21, depth: 0.05...0.45, size: 0.031...0.061, speed: 0.18...0.26, sway: 0.04, spin: 120, flip: 0.5, sound: .rustle),
            Emitter(sprites: foil, count: 32, seed: 23, depth: 0.55...0.85, size: 0.06...0.105, speed: 0.3...0.38, sway: 0.05, spin: 140, flip: 0.5),
            Emitter(sprites: Array(foil.prefix(3)), count: 3, seed: 25, depth: 0.95...1, size: 0.24...0.3, speed: 0.5...0.6, spin: 60, flip: 0.3, blur: 0.05, opacity: 0.9),
        ]
        if !ribbons.isEmpty {
            emitters.append(Emitter(sprites: ribbons, count: 18, seed: 22, depth: 0.2...0.45, size: 0.1...0.14, speed: 0.15...0.18, sway: 0.04, spin: 24, tilt: 60))
            emitters.append(Emitter(sprites: ribbons, count: 7, seed: 24, depth: 0.6...0.8, size: 0.15...0.2, speed: 0.24...0.28, sway: 0.04, spin: 24, tilt: 60))
        }
        return Look(cover: foil[0], emitters: emitters)
    }

    private static let snow = Effect(id: "snow", title: "Snow Globe", looks: [
        snowfall([
            "flake_fern", "flake_star", "flake_1", "flake_plate", "flake_twelve", "flake_sector", "flake_2",
            "flake_stellar_plate", "flake_needles", "flake_lace", "flake_triangle", "flake_3", "flake_capped",
        ]),
        snowfall(["snow_clump", "snow_grain", "flake_star"]),
        snowfall(["paper_flake_1", "paper_flake_2", "paper_flake_3"]),
    ])

    private static func snowfall(_ flakes: [String]) -> Look {
        Look(cover: flakes[0], emitters: [
            Emitter(sprites: flakes, count: 95, seed: 5, depth: 0.02...0.25, size: 0.012...0.024, speed: 0.09...0.14, sway: 0.02, sound: .glints),
            Emitter(sprites: flakes, count: 31, seed: 6, depth: 0.25...0.45, size: 0.035...0.06, speed: 0.1...0.13, sway: 0.03, spin: 20),
            Emitter(sprites: flakes, count: 24, seed: 12, depth: 0.6...0.85, size: 0.046...0.09, speed: 0.18...0.24, sway: 0.04, spin: 26),
            Emitter(sprites: Array(flakes.prefix(3)), count: 3, seed: 13, depth: 0.95...1, size: 0.16...0.24, speed: 0.34...0.42, blur: 0.05, opacity: 0.85),
        ])
    }

    static let bell = Effect(id: "bell", title: "Bell", looks: [
        hanging(.gold, ["bell_gold", "fir_twig", "fir_bow"]),
        hanging(.silver, ["bell_silver", "bow_blush"]),
        hanging(.sleigh, ["sleigh_bell"]),
    ])

    private static func hanging(_ kind: Bell.Kind, _ sprites: [String]) -> Look {
        Look(cover: sprites[0], emitters: [Emitter(mechanic: .bell(kind), sprites: sprites + ["wire"], depth: 1...1, size: 1...1, isFlat: true)])
    }

    private static let tree = Effect(id: "tree", title: "Christmas Tree", looks: [
        trees("tree_decorated", gifts: ["gift", "gift", "gift"]),
        trees("tree_lights", gifts: ["gift", "gift", "gift"]),
        trees("tree_prop_tree_1", gifts: ["gifts_prop_gift_1", "gifts_prop_gift_2", "gifts_prop_gift_3"]),
    ])

    private static func trees(_ tree: String, gifts: [String]) -> Look {
        func gift(_ sprite: String, x: Float, y: Float, size: Float) -> Emitter {
            Emitter(mechanic: .prop(x: x, y: y), sprites: [sprite], depth: 0.62...0.62, size: size...size)
        }
        return Look(cover: tree, emitters: [
            Emitter(mechanic: .tree, sprites: [tree, "warm_light"], count: 110, seed: 32, depth: 0.08...0.08, size: 1.5...1.5, sound: .glints),
            gift(gifts[0], x: 0.86, y: 1.64, size: 0.3),
            gift(gifts[1], x: 0.64, y: 1.69, size: 0.2),
            gift(gifts[2], x: 0.13, y: 1.68, size: 0.22),
        ])
    }

    private static let fairyLights = Effect(id: "fairy_lights", title: "Fairy Lights", looks: [
        strand(.retro, ["retro_bulb_red", "retro_bulb_yellow", "retro_bulb_green", "retro_bulb_blue", "retro_bulb_pink", "wire"], count: 13, size: 0.12),
        strand(.flags, ["flag_green", "flag_red", "flag_blue", "flag_gold", "flag_blush", "wire"], count: 7, size: 0.115),
        strand(.fir, ["fir", "ball_red", "ball_gold", "ball_green", "warm_light", "fir_bow"], count: 7, size: 0.085),
        strand(.garland, ["bulb", "wire"], count: 11, size: 0.085),
    ])

    private static func strand(_ mechanic: Emitter.Mechanic, _ sprites: [String], count: Int, size: Float) -> Look {
        Look(cover: sprites[0], emitters: [Emitter(mechanic: mechanic, sprites: sprites, count: count, depth: 0.1...0.1, size: size...size, sound: .glints)])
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
