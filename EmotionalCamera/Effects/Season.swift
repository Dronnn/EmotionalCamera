//
//  Season.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

nonisolated extension Effect {
    /// Month and day as one number: 1201 is the first of December. A range may pass the New Year.
    private struct Season {
        let first: Int
        let last: Int
        let effects: [String]

        func contains(_ day: Int) -> Bool {
            first <= last ? (first...last).contains(day) : day >= first || day <= last
        }
    }

    private static let seasons = [
        Season(first: 1201, last: 114, effects: ["tree", "bell"]),
        Season(first: 201, last: 214, effects: ["rose_petals", "paper_hearts"]),
        Season(first: 301, last: 430, effects: ["tulips", "sakura"]),
        Season(first: 310, last: 317, effects: ["clover"]),
        Season(first: 320, last: 430, effects: ["easter_eggs"]),
        Season(first: 901, last: 1130, effects: ["autumn_leaves"]),
        Season(first: 1015, last: 1031, effects: ["halloween"]),
        Season(first: 1115, last: 1130, effects: ["harvest"]),
    ]
    /// These three need no purchase, so they are always at hand.
    private static let free = ["hearts_glass", "confetti_foil", "snow"]
    private static let always = ["fairy_lights", "firework_show", "balloons", "bubbles", "butterflies", "rose_petals"]

    var isFree: Bool { Self.free.contains(id) }

    /// Effects that are shown at once. The rest of the library is behind the button at the end of the row.
    static func featured(on date: Date, in calendar: Calendar = .current) -> [Effect] {
        let day = calendar.component(.month, from: date) * 100 + calendar.component(.day, from: date)
        var seen = Set<String>()
        return (free + seasons.filter { $0.contains(day) }.flatMap(\.effects) + always)
            .filter { seen.insert($0).inserted }
            .compactMap { id in library.first { $0.id == id } }
    }
}
