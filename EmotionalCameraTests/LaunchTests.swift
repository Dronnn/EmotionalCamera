//
//  LaunchTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Foundation
import Testing
@testable import EmotionalCamera

@MainActor
struct LaunchTests {
    @Test func onlyAnUpdateWithNewsShowsCards() {
        let first = Launch(previous: nil, version: "1.0")
        #expect(first.isFirst)
        #expect(first.news.isEmpty)
        #expect(Launch(previous: "1.0", version: "1.0").news.isEmpty)
        #expect(Launch(previous: "1.1", version: "1.0").news.isEmpty)
        #expect(Launch(previous: "1.0", version: "1.1").news.isEmpty)
        let update = Launch(previous: "0.9", version: "1.0")
        #expect(!update.isFirst)
        #expect(update.news.map(\.id) == ["confetti", "snow", "stickers", "words", "frames", "two_cameras", "bell", "sounds", "lock_screen", "save"])
    }

    @Test func aNewsCardNeverTurnsAnEffectOff() async throws {
        let camera = CameraModel()
        let snow = try #require(Effect.library.first { $0.id == "snow" })
        camera.turnOn("missing")
        #expect(camera.active.isEmpty)
        camera.turnOn("snow")
        #expect(camera.look(of: snow) == 0)
        camera.choose(1, of: snow)
        camera.turnOn("snow")
        #expect(camera.look(of: snow) == 1)
        #expect(camera.active.count == 1)
        await waitForEngine(camera)
    }

    @Test func controlsKeepTheOrderAndTuningWithinTheContextLimit() async throws {
        let camera = CameraModel()
        for effect in Effect.library.reversed() { camera.choose(effect.looks.count - 1, of: effect) }
        camera.tuning = EffectTuning(amount: 0.5, size: 1.5, depth: -0.2, sound: 0)
        let data = try JSONEncoder().encode(camera.context)
        #expect(data.count < 4096)
        var context = try JSONDecoder().decode(CameraIntent.AppContext.self, from: data)
        context.selfie = false
        camera.restore(.init(selfie: true))
        camera.restore(context)
        #expect(camera.position == .back)
        #expect(camera.context == context)
        context.selfie = true
        camera.restore(context)
        #expect(camera.position == .front)
        await waitForEngine(camera)
    }

    @Test func restorationIgnoresMissingAndRepeatedLooks() async {
        let camera = CameraModel()
        camera.restore(.init(selfie: false, looks: [
            .init(id: "missing", index: 0), .init(id: "snow", index: -1),
            .init(id: "snow", index: 1), .init(id: "snow", index: 0),
        ], size: 30))
        #expect(camera.context.looks == [.init(id: "snow", index: 1)])
        #expect(camera.tuning == EffectTuning())
        await waitForEngine(camera)
    }

    @Test func theActivitySelectsItsOwnVideoEvenWhenItArrivesFirst() throws {
        let files = FileManager.default
        let root = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let session = root.appending(path: "session"), storage = root.appending(path: "storage")
        try files.createDirectory(at: session, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: root) }
        try files.createDirectory(at: storage, withIntermediateDirectories: true)
        try Data([1]).write(to: session.appending(path: "one.mp4"))
        try Data([2]).write(to: session.appending(path: "two.saved.mp4"))

        var locked = LockedVideos(requested: "two.saved.mp4")
        #expect(locked.next == nil)
        locked.videos = try LockedVideos.moveVideos(from: session, to: storage, temporary: root)
        #expect(locked.next == root.appending(path: "two.saved.mp4"))
        locked.requested = nil
        #expect(locked.next == storage.appending(path: "one.mp4"))
        #expect(try Data(contentsOf: #require(locked.next)) == Data([1]))
        #expect(try files.contentsOfDirectory(atPath: session.path()).isEmpty)
    }
}
