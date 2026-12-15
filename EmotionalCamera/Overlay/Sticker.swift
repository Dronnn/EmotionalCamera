//
//  Sticker.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import UIKit

struct Sticker: Identifiable {
    let id: String
    let title: LocalizedStringResource
    /// Asset names of the looks, up to three.
    let looks: [String]

    init(id: String, title: LocalizedStringResource, looks: Int) {
        self.id = id
        self.title = title
        self.looks = (1...looks).map { "sticker_\(id)_\($0)" }
    }

    /// The assets are vectors, so the picture stays sharp when the sticker is made larger.
    func image(look: Int) -> CGImage? {
        guard let picture = UIImage(named: looks[look]) else { return nil }
        let size = CGSize(width: 900, height: 900), format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in picture.draw(in: CGRect(origin: .zero, size: size)) }.cgImage
    }

    static let library = [
        Sticker(id: "red_heart", title: "Heart", looks: 3),
        Sticker(id: "gold_star", title: "Star", looks: 3),
        Sticker(id: "ribbon_bow", title: "Bow", looks: 3),
        Sticker(id: "smile_happy", title: "Smile", looks: 1),
        Sticker(id: "smile_kiss", title: "Kiss", looks: 1),
        Sticker(id: "red_rose", title: "Rose", looks: 3),
        Sticker(id: "birthday_cake", title: "Birthday Cake", looks: 1),
        Sticker(id: "balloon_bunch", title: "Balloons", looks: 1),
        Sticker(id: "gift_box", title: "Gift", looks: 3),
        Sticker(id: "christmas_tree", title: "Christmas Tree", looks: 1),
        Sticker(id: "santa_hat", title: "Santa Hat", looks: 1),
        Sticker(id: "cat", title: "Cat", looks: 1),
        Sticker(id: "rising_sun", title: "Sun", looks: 1),
        Sticker(id: "rainbow", title: "Rainbow", looks: 3),
        Sticker(id: "party_crown", title: "Crown", looks: 3),
        Sticker(id: "love_letter", title: "Love Letter", looks: 3),
        Sticker(id: "party_hat", title: "Party Hat", looks: 3),
        Sticker(id: "champagne_glass", title: "Champagne Glass", looks: 3),
        Sticker(id: "sparkler", title: "Sparkler", looks: 3),
        Sticker(id: "tinsel_garland", title: "Tinsel Garland", looks: 3),
        Sticker(id: "party_balloon", title: "Party Balloon", looks: 3),
        Sticker(id: "midnight_clock", title: "Midnight Clock", looks: 3),
        Sticker(id: "noisemaker", title: "Noisemaker", looks: 3),
        Sticker(id: "streamer_ribbon", title: "Streamer", looks: 3),
        Sticker(id: "champagne_bottle", title: "Champagne Bottle", looks: 3),
        Sticker(id: "party_glasses", title: "Party Glasses", looks: 3),
        Sticker(id: "number_balloon", title: "Number Balloon", looks: 3),
        Sticker(id: "red_lantern", title: "Red Lantern", looks: 3),
        Sticker(id: "red_envelope", title: "Red Envelope", looks: 3),
        Sticker(id: "dumplings", title: "Dumplings", looks: 3),
        Sticker(id: "firecrackers", title: "Firecrackers", looks: 3),
        Sticker(id: "mandarin_oranges", title: "Mandarin Oranges", looks: 3),
        Sticker(id: "chinese_knot", title: "Chinese Knot", looks: 3),
        Sticker(id: "paper_cutting", title: "Paper Cutting", looks: 3),
        Sticker(id: "goat_figurine", title: "Goat", looks: 3),
        Sticker(id: "plum_blossom", title: "Plum Blossom", looks: 3),
        Sticker(id: "rice_cake", title: "Rice Cake", looks: 3),
        Sticker(id: "goat_ears", title: "Goat Ears", looks: 3),
        Sticker(id: "gold_ingot", title: "Gold Ingot", looks: 3),
        Sticker(id: "tulip_bouquet", title: "Tulip Bouquet", looks: 3),
        Sticker(id: "chocolate_box", title: "Chocolate Box", looks: 3),
        Sticker(id: "teddy_bear", title: "Teddy Bear", looks: 3),
        Sticker(id: "heart_balloon", title: "Heart Balloon", looks: 3),
        Sticker(id: "cupid_arrow", title: "Cupid’s Arrow", looks: 3),
        Sticker(id: "heart_candle", title: "Heart Candle", looks: 3),
        Sticker(id: "ring_box", title: "Ring Box", looks: 3),
        Sticker(id: "heart_glasses", title: "Heart Glasses", looks: 3),
        Sticker(id: "heart_earrings", title: "Heart Earrings", looks: 3),
        Sticker(id: "lace_heart", title: "Lace Heart", looks: 3),
        Sticker(id: "perfume_bottle", title: "Perfume Bottle", looks: 3),
        Sticker(id: "mimosa_branch", title: "Mimosa Branch", looks: 3),
        Sticker(id: "spring_flower", title: "Spring Flower", looks: 3),
        Sticker(id: "greeting_card", title: "Greeting Card", looks: 3),
        Sticker(id: "flower_vase", title: "Flower Vase", looks: 3),
        Sticker(id: "pearl_earrings", title: "Pearl Earrings", looks: 3),
        Sticker(id: "silk_scarf", title: "Silk Scarf", looks: 3),
        Sticker(id: "flower_crown", title: "Flower Crown", looks: 3),
        Sticker(id: "crescent_moon", title: "Crescent Moon", looks: 3),
        Sticker(id: "lantern_fanoos", title: "Ramadan Lantern", looks: 3),
        Sticker(id: "dates_bowl", title: "Dates", looks: 3),
        Sticker(id: "star_ornament", title: "Star Ornament", looks: 3),
        Sticker(id: "shamrock", title: "Shamrock", looks: 3),
        Sticker(id: "pot_of_gold", title: "Pot of Gold", looks: 3),
        Sticker(id: "horseshoe", title: "Horseshoe", looks: 3),
        Sticker(id: "leprechaun_hat", title: "Leprechaun Hat", looks: 3),
        Sticker(id: "green_glasses", title: "Green Glasses", looks: 3),
        Sticker(id: "green_bow_tie", title: "Green Bow Tie", looks: 3),
        Sticker(id: "gold_coin", title: "Gold Coin", looks: 3),
    ]
}
