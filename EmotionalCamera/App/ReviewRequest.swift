//
//  ReviewRequest.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 19.12.2026.
//

import Foundation

/// Counts saved videos and asks for a review once per version.
struct ReviewRequest {
    let defaults: UserDefaults
    let version: String

    init(defaults: UserDefaults = .standard, version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "") {
        self.defaults = defaults
        self.version = version
    }

    /// From the fifth save until `requested()` is called for this version.
    var isTime: Bool { defaults.integer(forKey: "reviewSaves") >= 5 && defaults.string(forKey: "reviewVersion") != version }

    func saved() {
        defaults.set(defaults.integer(forKey: "reviewSaves") + 1, forKey: "reviewSaves")
    }

    /// Remembers this version and starts the count from zero.
    func requested() {
        defaults.set(version, forKey: "reviewVersion")
        defaults.set(0, forKey: "reviewSaves")
    }
}
