//
//  Launch.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

/// Only versions with something to show have a list.
struct NewsCard: Identifiable {
    enum Artwork {
        case picture(String)
        case symbol(String)
    }

    enum Action {
        case effect(String)
        case stickers
        case frames
        case caption
        case window
    }

    let id: String
    let artwork: Artwork
    let title: LocalizedStringResource
    let text: LocalizedStringResource
    var action: Action? = nil

    static let byVersion: [String: [Self]] = [
        "1.0": [
            NewsCard(id: "confetti", artwork: .picture("foil_heart_red"), title: "Live effects", text: "Confetti, hearts, snow and more, right while you film.", action: .effect("confetti_foil")),
            NewsCard(id: "snow", artwork: .picture("flake_fern"), title: "In front and behind", text: "Some of it flies behind you.", action: .effect("snow")),
            NewsCard(id: "stickers", artwork: .picture("sticker_gold_star_1"), title: "Stickers", text: "Move, turn and resize them with your fingers.", action: .stickers),
            NewsCard(id: "words", artwork: .picture("sticker_greeting_card_1"), title: "Your words", text: "Add a greeting in a beautiful font.", action: .caption),
            NewsCard(id: "frames", artwork: .picture("frame_christmas_v1_small"), title: "Frames", text: "Put the whole picture in a festive frame.", action: .frames),
            NewsCard(id: "two_cameras", artwork: .symbol("pip"), title: "Two cameras at once", text: "Show your face in a small window.", action: .window),
            NewsCard(id: "bell", artwork: .picture("bell_gold"), title: "Bells that ring", text: "Hang a bell, move it, shake your iPhone.", action: .effect("bell")),
            NewsCard(id: "sounds", artwork: .symbol("speaker.wave.2"), title: "Sounds", text: "Effects ring, rustle and pop in the video."),
            NewsCard(id: "lock_screen", artwork: .symbol("lock"), title: "From the Lock Screen", text: "Start filming without opening the app."),
            NewsCard(id: "save", artwork: .symbol("scissors"), title: "Save your way", text: "Trim the video, choose the quality, share it."),
        ],
    ]
}

struct Launch {
    let previous: String?
    let version: String

    var isFirst: Bool { previous == nil }

    var news: [NewsCard] {
        guard let previous, previous.compare(version, options: .numeric) == .orderedAscending else { return [] }
        return NewsCard.byVersion[version] ?? []
    }

    static func current() -> Self {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        #if targetEnvironment(simulator)
        let environment = ProcessInfo.processInfo.environment
        if environment["SKIP_INTRO"] == "1" { return Launch(previous: version, version: version) }
        if let previous = environment["SIMULATED_VERSION"] {
            return Launch(previous: previous.isEmpty ? nil : previous, version: version)
        }
        #endif
        return Launch(previous: UserDefaults.standard.string(forKey: "lastVersion"), version: version)
    }

    func remember() {
        UserDefaults.standard.set(version, forKey: "lastVersion")
    }
}
