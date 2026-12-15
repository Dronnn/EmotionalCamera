//
//  Launch.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

/// Only versions with something to show have a list.
struct NewsCard: Identifiable {
    let id: String
    let picture: String
    let title: LocalizedStringResource
    let text: LocalizedStringResource

    static let byVersion: [String: [Self]] = [
        "1.0": [
            NewsCard(id: "bell", picture: "bell_gold", title: "Bells that ring", text: "Hang a bell, move it, shake your iPhone."),
            NewsCard(id: "snow", picture: "flake_fern", title: "Real snowflakes", text: "Thirteen kinds fall together."),
            NewsCard(id: "fairy_lights", picture: "retro_bulb_red", title: "New garlands", text: "Retro bulbs, flags and fir."),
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
