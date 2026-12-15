//
//  Sticker.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

struct Sticker: Identifiable {
    let id: String
    let title: LocalizedStringResource
    /// Asset names of the three looks.
    let looks: [String]

    static let library = [
        Sticker(id: "heart", title: "Heart", looks: ["heart_glass_front", "heart_pearl", "heart_deep"]),
        Sticker(id: "snowflake", title: "Snowflake", looks: ["flake_1", "flake_2", "flake_3"]),
        Sticker(id: "ribbon", title: "Ribbon", looks: ["ribbon_gold", "ribbon_blush", "foil_gold"]),
        Sticker(id: "christmas", title: "Christmas", looks: ["tree_decorated", "tree_lights", "gift"]),
        Sticker(id: "ornament", title: "Ornament", looks: ["ornament_gold", "ornament_blush", "sprig_bell"]),
        Sticker(id: "flat_heart", title: "Flat Heart", looks: ["flat_heart_red", "flat_heart_rose", "flat_heart_ivory"]),
    ]
}
