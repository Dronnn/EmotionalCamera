//
//  ReviewRequestTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 19.12.2026.
//

import Foundation
import Testing
@testable import EmotionalCamera

@MainActor
struct ReviewRequestTests {
    private let suite = "ReviewRequestTests.\(UUID().uuidString)"

    /// Saves videos and tells after which of them the window was shown.
    private func shown(after saves: ClosedRange<Int>, version: String, isFree: (Int) -> Bool = { _ in true }) -> [Int] {
        let request = ReviewRequest(defaults: UserDefaults(suiteName: suite)!, version: version)
        return saves.filter {
            request.saved()
            guard request.isTime, isFree($0) else { return false }
            request.requested()
            return true
        }
    }

    @Test func asksOnceForAVersionAfterFiveSaves() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(shown(after: 1...20, version: "1.0") == [5])
    }

    @Test func countsFromZeroForTheNextVersion() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(shown(after: 1...5, version: "1.0") == [5])
        #expect(shown(after: 1...20, version: "1.1") == [5])
    }

    @Test func aPostponedRequestComesWithTheNextSave() {
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        #expect(shown(after: 1...10, version: "1.0") { $0 != 5 } == [6])
    }
}
