//
//  ProTests.swift
//  EmotionalCameraTests
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Foundation
import StoreKit
import StoreKitTest
import Testing
@testable import EmotionalCamera

@MainActor
@Suite(.serialized)
struct ProTests {
    private func effect(_ id: String) throws -> Effect {
        try #require(Effect.library.first { $0.id == id })
    }

    @Test func theFreeSet() {
        #expect(Effect.library.filter(\.isFree).map(\.id).sorted() == ["balloons", "confetti_foil", "fairy_lights", "hearts_glass", "snow"])
        #expect(Effect.featured(on: .now).prefix(5).filter(\.isFree).count == 5)
        #expect(CaptionFont.library.filter(\.isFree).count == 5)
        #expect(Sticker.library.filter(\.isFree).count == 24)
        #expect(PictureFrame.library.filter(\.isFree).map(\.id) == ["museum"])
    }

    @Test func paidThingsAreShownButNotRecorded() async throws {
        let model = CameraModel(pro: Pro(isOwned: false))
        await model.start()
        model.toggle(try effect("snow"))
        #expect(!model.usesPaid)
        model.toggle(try effect("tree"))
        model.toggle(PictureFrame.library[2])
        model.set(Caption(text: "Hi", font: CaptionFont.library[5]), isNew: true)
        model.add(Sticker.library[24], look: 0)
        #expect(model.active.count == 2)
        #expect(model.usesPaid)
        await model.startRecording()
        #expect(model.phase == .ready)
        #expect(model.asksToTurnOffPaid)

        model.turnOffPaid()
        #expect(!model.usesPaid)
        #expect(model.active.map(\.effect.id) == ["snow"])
        #expect(model.frame == nil)
        #expect(model.items.map(\.content) == [.text(Caption(text: "Hi"))])
        await model.startRecording()
        #expect(model.isRecording)
        await model.suspend()
    }

    @Test func ultraHDOpensThePurchase() async {
        let model = CameraModel(pro: Pro(isOwned: false))
        await model.start()
        await model.toggleResolution()
        #expect(model.showsPro)
        #expect(model.resolution == .fullHD)
        await model.suspend()
    }

    @Test func recordingHasTheMarkAndIsSavedAsItIs() async throws {
        let free = CameraModel(pro: Pro(isOwned: false)), paid = CameraModel(pro: Pro(isOwned: true))
        let marked = try await Self.record(with: free), clean = try await Self.record(with: paid)
        defer { for url in [marked, clean] { try? FileManager.default.removeItem(at: url) } }
        let height = CGFloat(try #require(Watermark.image(for: 1080)).height)
        let origin = Watermark.origin(in: nil, height: height / 1920)
        let place = CGRect(x: origin.x * 1080, y: origin.y * 1920, width: 1080 * 0.29 * 1.08, height: height)
        // Letters have many steep edges, the simulated camera has none there.
        func edges(_ url: URL) async throws -> Int {
            let picture = try await Self.picture(of: url)
            var count = 0
            for y in Int(place.minY)..<Int(place.maxY) { for x in Int(place.minX)..<Int(place.maxX) {
                let at = (y * 1080 + x) * 4 + 1
                if abs(Int(picture[at]) - Int(picture[at + 8])) > 40 { count += 1 }
            } }
            return count
        }
        let letters = try await edges(marked), empty = try await edges(clean)
        #expect(letters > 1000 && letters > 5 * empty, "\(letters) and \(empty)")

        let export = ExportModel(source: marked)
        await export.load()
        #expect(try await export.file() == marked)
        #expect(export.progress == nil)

        // A cancelled copy is never given to Photos.
        export.settings.quality = .small
        let saving = Task { try await export.file() }
        while export.progress == nil { await Task.yield() }
        export.removeCopy()
        await #expect(throws: CancellationError.self) { try await saving.value }
        #expect(export.progress == nil)
    }

    @Test func theMarkIsDrawnOnlyInItsPlace() throws {
        let renderer = try Renderer()
        func render() throws -> [UInt8] {
            let input = try makeBuffer(width: 1080, height: 1920) { _, _ in (60, 90, 120) }, output = try makeBuffer(width: 1080, height: 1920) { _, _ in (0, 0, 0) }
            let textures = try [input, output].map { try #require(renderer.texture(from: $0)) }
            let commands = try #require(renderer.queue.makeCommandBuffer())
            renderer.draw(frame: try #require(CVMetalTextureGetTexture(textures[0])), mask: nil, time: 0, into: try #require(CVMetalTextureGetTexture(textures[1])), using: commands)
            commands.commit()
            commands.waitUntilCompleted()
            CVPixelBufferLockBaseAddress(output.pixels, .readOnly)
            defer { CVPixelBufferUnlockBaseAddress(output.pixels, .readOnly) }
            let data = try #require(CVPixelBufferGetBaseAddress(output.pixels)), row = CVPixelBufferGetBytesPerRow(output.pixels)
            return (0..<1920).flatMap { y in (0..<1080).map { data.load(fromByteOffset: y * row + $0 * 4 + 1, as: UInt8.self) } }
        }
        let before = try render()
        try renderer.setMark(true)
        let after = try render()
        let height = CGFloat(try #require(Watermark.image(for: 1080)).height), origin = Watermark.origin(in: nil, height: height / 1920)
        let place = CGRect(x: origin.x * 1080, y: origin.y * 1920, width: 1080 * 0.29 * 1.08, height: height).insetBy(dx: -2, dy: -2)
        let changed = before.indices.filter { before[$0] != after[$0] }
        #expect(changed.count > 3000)
        #expect(changed.allSatisfy { place.contains(CGPoint(x: $0 % 1080, y: $0 / 1080)) })
        try renderer.setMark(false)
        #expect(try render() == before)
    }

    @Test func markStaysInsideEveryFrame() throws {
        for look in PictureFrame.library.flatMap(\.looks) {
            let height = CGFloat(try #require(Watermark.image(for: 1080)).height) / 1920
            let origin = Watermark.origin(in: look.window, height: height)
            #expect(look.window.contains(CGRect(x: origin.x + 0.0116, y: origin.y, width: 0.29, height: height)))
            let recording = URL.temporaryDirectory.appending(path: "A.\(look.sprite).mp4")
            #expect(PictureFrame.window(of: recording) == look.window)
        }
        #expect(PictureFrame.window(of: URL.temporaryDirectory.appending(path: "A.mp4")) == nil)
        #expect(PictureFrame.window(of: URL.temporaryDirectory.appending(path: "A.saved.mp4")) == nil)
    }

    // The unsigned app on GitHub gets no purchases from the test store.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CI"] == nil))
    func purchaseOpensProAndARefundClosesIt() async throws {
        let session = try SKTestSession(configurationFileNamed: "Pro")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let pro = Pro(isOwned: false)
        // The test store needs a moment to take over from the real one.
        for _ in 0..<600 where pro.product == nil {
            await pro.load()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(pro.price == "$9.99")
        let transaction = try await session.buyProduct(identifier: Pro.id)
        for _ in 0..<600 where !pro.isOwned {
            await pro.refresh()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(pro.isOwned)
        try session.refundTransaction(identifier: UInt(transaction.id))
        for _ in 0..<600 where pro.isOwned {
            try await Task.sleep(for: .milliseconds(50))
            await pro.refresh()
        }
        #expect(!pro.isOwned)
    }

    private static func record(with model: CameraModel) async throws -> URL {
        await model.start()
        let engine = try #require(model.engine)
        await model.startRecording()
        let start = await engine.receivedFrames
        #expect(await waitUntil { await engine.receivedFrames >= start + 60 })
        await model.stopRecording()
        guard case let .result(url) = model.phase else { throw CameraEngine.Failure.notRecording }
        return url
    }

    private static func picture(of movie: URL) async throws -> [UInt8] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.requestedTimeToleranceBefore = .zero
        let image = try await generator.image(at: CMTime(value: 15, timescale: 60)).image
        var bytes = [UInt8](repeating: 0, count: 1080 * 1920 * 4)
        try withPixels(width: 1080, height: 1920) { $0.draw(image, in: CGRect(x: 0, y: 0, width: 1080, height: 1920)) } use: { data, row in
            for y in 0..<1920 { for x in 0..<4320 { bytes[y * 4320 + x] = data.load(fromByteOffset: y * row + x, as: UInt8.self) } }
        }
        return bytes
    }
}
