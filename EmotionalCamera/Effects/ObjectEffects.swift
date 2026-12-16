//
//  ObjectEffects.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

nonisolated extension Effect {
    static let ornaments = shower("ornaments", "Ornaments", ["ornaments_ornament"], seed: 40, count: 22, size: 0.15, speed: 0.16, sound: .chimes, tilt: 18)
    static let candyCanes = shower("candy_canes", "Candy Canes", ["candy_canes_candy_cane"], seed: 41, count: 26, size: 0.16, speed: 0.23, sound: .rustle, spin: 38)
    static let lanterns = shower("lanterns", "Sky Lanterns", ["lanterns_sky_sky_lantern"], seed: 42, count: 20, size: 0.19, speed: -0.105, sound: .breeze, tilt: 9, glow: true)
    static let shootingStars = shower("shooting_stars", "Shooting Stars", ["shooting_stars_shooting_star"], seed: 43, count: 15, size: 0.21, speed: 0.65, sound: .glints, tilt: 3, sway: 0, drift: -1, light: true)

    static let paperHearts = shower("paper_hearts", "Paper Hearts", ["paper_hearts_heart"], seed: 44, count: 44, size: 0.12, speed: 0.19, sound: .rustle, tilt: 45, flip: 0.22)
    static let roses = shower("rose_petals", "Rose Petals", ["petals_rose_rose_petal"], seed: 45, count: 56, size: 0.11, speed: 0.16, sound: .breeze, spin: 40, sway: 0.06, flip: 0.26)
    static let candy = shower("candy", "Candy Hearts", ["candy_fall_lollipop", "candy_fall_wrapped_candy"], seed: 46, count: 34, size: 0.15, speed: 0.22, sound: .drops, spin: 45, hearts: true)
    static let teddyBears = shower("teddy_bears", "Teddy Bears", ["teddy_fall_bear", "teddy_fall_rattle"], seed: 47, count: 17, size: 0.21, speed: 0.15, sound: .chimes, tilt: 24)
    static let pearls = shower("pearls", "Pearls", ["pearls_pearl"], seed: 48, count: 62, size: 0.075, speed: 0.22, sound: .drops, tilt: 0, sway: 0.015)

    static let clover = shower("clover", "Clover", ["clover_fall_clover"], seed: 49, count: 42, size: 0.115, speed: 0.17, sound: .rustle, spin: 32, flip: 0.14)
    static let eggs = shower("easter_eggs", "Easter Eggs", ["easter_eggs_egg"], seed: 50, count: 25, size: 0.14, speed: 0.18, sound: .drops, tilt: 28)
    static let tulips = shower("tulips", "Tulips", ["tulips_fall_tulip"], seed: 51, count: 23, size: 0.19, speed: 0.15, sound: .breeze, tilt: 44, sway: 0.055)
    static let sakura = shower("sakura", "Cherry Blossoms", ["petals_sakura_flower", "petals_sakura_petal"], seed: 52, count: 65, size: 0.1, speed: 0.14, sound: .breeze, spin: 25, sway: 0.07, flip: 0.17)
    static let flowers = shower("flowers", "Flowers", ["flowers_floating_flower"], seed: 53, count: 37, size: 0.15, speed: 0.135, sound: .chimes, spin: 23)
    static let butterflies = shower("butterflies", "Butterflies", ["butterflies_monarch", "butterflies_morpho", "butterflies_swallowtail"], seed: 54, count: 25, size: 0.17, speed: -0.145, sound: .breeze, tilt: 28, sway: 0.11, drift: 0.35, flip: 2.1)
    static let feathers = shower("feathers", "Feathers", ["feathers_feather"], seed: 55, count: 28, size: 0.17, speed: 0.11, sound: .breeze, spin: 18, sway: 0.09, flip: 0.1)

    static let fireflies = shower("fireflies", "Fireflies", ["fireflies_firefly"], seed: 56, count: 65, size: 0.095, speed: -0.075, sound: .glints, sway: 0.09, light: true)
    static let bubbles = shower("bubbles", "Bubbles", ["bubbles_bubble"], seed: 57, count: 36, size: 0.175, speed: -0.18, sound: .drops, tilt: 0)
    static let seaBubbles = shower("sea_bubbles", "Under the Sea", ["sea_bubbles_bubble", "sea_bubbles_fish", "sea_bubbles_jellyfish"], seed: 58, count: 24, size: 0.18, speed: -0.135, sound: .drops, tilt: 15, sway: 0.075)
    static let paperPlanes = shower("paper_planes", "Paper Planes", ["paper_planes_paper_plane"], seed: 59, count: 15, size: 0.19, speed: -0.31, sound: .rustle, tilt: 7, sway: 0.02, drift: 1.15)
    // A large balloon crossing the subject plane would pop in front of the face in a single frame.
    static let balloons = shower("balloons", "Balloons", ["balloons_foil_balloon", "balloons_glossy_balloon"], seed: 60, count: 19, size: 0.22, speed: -0.17, sound: .drops, tilt: 12, sway: 0.055, depthSway: 0)

    static let leaves = shower("autumn_leaves", "Autumn Leaves", ["leaves_autumn_maple_leaf", "leaves_autumn_oak_leaf"], seed: 61, count: 40, size: 0.15, speed: 0.19, sound: .rustle, spin: 40, sway: 0.075, flip: 0.24)
    static let harvest = shower("harvest", "Harvest", ["harvest_fall_acorn", "harvest_fall_berries", "harvest_fall_wheat_ear"], seed: 62, count: 33, size: 0.145, speed: 0.21, sound: .rustle, spin: 32)
    static let halloween = shower("halloween", "Ghosts and Bats", ["ghosts_ghost", "bats_bat"], seed: 63, count: 22, size: 0.18, speed: -0.15, sound: .breeze, tilt: 20, sway: 0.09, drift: -1.35)
    static let coins = shower("gold_coins", "Gold Coins", ["gold_coins_coin"], seed: 64, count: 50, size: 0.11, speed: 0.36, sound: .chimes, spin: 65, sway: 0.015, flip: 0.9)
    static let medals = shower("medals", "Medals", ["medals_fall_medal", "medals_fall_star"], seed: 65, count: 26, size: 0.16, speed: 0.22, sound: .chimes, tilt: 28, flip: 0.12)
    static let stars = shower("gold_stars", "Gold Stars", ["stars_gold_star"], seed: 66, count: 47, size: 0.115, speed: 0.2, sound: .glints, spin: 54, flip: 0.18)

    static let icicles = Effect(id: "icicles", title: "Icicles", looks: (1...3).map { index in
        let ice = "icicles_icicle_garland_\(index)"
        return Look(cover: ice, emitters: [Emitter(mechanic: .icicles, sprites: [ice], seed: 67, depth: 0.15...0.15, size: 1...1, sound: .glints)])
    })

    static let candles = Effect(id: "candles", title: "Candlelight", looks: (1...3).map { index in
        let candle = "candles_candle_\(index)"
        return Look(cover: candle, emitters: [Emitter(mechanic: .candles, sprites: [candle, "warm_light"], seed: 68, depth: 0.62...0.62, size: 0.3...0.3, sound: .breeze)])
    })

    /// Size and speed are for the nearest layer. Negative speed makes the sprites rise.
    private static func shower(_ id: String, _ title: LocalizedStringResource, _ kinds: [String], seed: UInt64,
                               count: Int, size: Float, speed: Float, sound: Soundtrack.Ambience,
                               tilt: Float = 180, spin: Float = 0, sway: Float = 0.04, drift: Float = 0, flip: Float = 0,
                               depthSway: Float = 0.36, light: Bool = false, glow: Bool = false, hearts: Bool = false) -> Effect {
        Effect(id: id, title: title, looks: (1...3).map { index in
            var sprites = kinds.map { "\($0)_\(index)" }
            if hearts { sprites.append(["heart_deep", "heart_pearl", "heart_lilac"][index - 1]) }
            if glow { sprites.append("warm_light") }
            func layer(_ number: UInt64, _ amount: Int, _ depth: ClosedRange<Float>, _ scale: ClosedRange<Float>) -> Emitter {
                let pace = abs(speed)
                return Emitter(sprites: sprites, count: amount, seed: seed * 3 + number, depth: depth, depthSway: number == 1 ? depthSway : 0,
                               size: (size * scale.lowerBound)...(size * scale.upperBound), speed: (pace * scale.lowerBound)...(pace * scale.upperBound),
                               rises: speed < 0, drift: drift, hasGlow: glow, sway: sway, spin: spin, flip: flip, flipFloor: 0.32, tilt: tilt,
                               isLight: light, sound: number == 0 ? sound : nil)
            }
            return Look(cover: sprites[0], emitters: [
                layer(0, count - 2 * (count / 4), 0.06...0.37, 0.36...0.61),
                layer(1, count / 4, 0.38...0.62, 0.61...0.8),
                layer(2, count / 4, 0.63...0.92, 0.8...1),
            ])
        })
    }
}
