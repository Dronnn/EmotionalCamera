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

    @Test func savedVideoHasTheMarkOnlyInItsPlace() async throws {
        let source = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).mp4")
        let writer = try MovieWriter(url: source, resolution: .fullHD, audioSettings: nil)
        writer.startSessionIfNeeded(at: .zero)
        let frame = try makeBuffer(width: 1080, height: 1920) { _, _ in (60, 90, 120) }
        for index in 0..<30 {
            try writer.append(frame, at: CMTime(value: CMTimeValue(index), timescale: 60))
            try await Task.sleep(for: .milliseconds(8))
        }
        try await writer.finish()
        let export = ExportModel(source: source)
        await export.load()
        let marked = try await export.file(marked: true)
        #expect(marked != source)
        defer {
            export.removeCopy()
            try? FileManager.default.removeItem(at: source)
        }

        let before = try await Self.picture(of: source), after = try await Self.picture(of: marked)
        let height = CGFloat(try #require(Watermark.image(for: 1080)).height)
        let origin = Watermark.origin(in: nil, height: height / 1920)
        let place = CGRect(x: origin.x * 1080, y: origin.y * 1920, width: 1080 * 0.29 * 1.08, height: height).insetBy(dx: -4, dy: -4)
        var inside = 0, outside = 0
        for y in 0..<1920 { for x in 0..<1080 where abs(Int(before[(y * 1080 + x) * 4 + 1]) - Int(after[(y * 1080 + x) * 4 + 1])) > 12 {
            if place.contains(CGPoint(x: x, y: y)) { inside += 1 } else { outside += 1 }
        } }
        #expect(inside > 3000)
        #expect(outside == 0)
        // After the purchase the same video is saved without the mark.
        #expect(try await export.file(marked: false) == source)

        // A cancelled copy is never given to Photos.
        export.settings.quality = .small
        let saving = Task { try await export.file(marked: true) }
        while export.progress == nil { await Task.yield() }
        export.removeCopy()
        await #expect(throws: CancellationError.self) { try await saving.value }
        #expect(export.progress == nil)
    }

    @Test func markStaysInsideEveryFrame() throws {
        for look in PictureFrame.library.flatMap(\.looks) {
            let height = CGFloat(try #require(Watermark.image(for: 1080)).height) / 1920
            let origin = Watermark.origin(in: look.window, height: height)
            #expect(look.window.contains(CGRect(x: origin.x + 0.0116, y: origin.y, width: 0.29, height: height)))
            let recording = URL.temporaryDirectory.appending(path: "A.\(look.sprite).mp4")
            #expect(PictureFrame.window(of: recording) == look.window)
            #expect(Watermark.Stamp(width: 1080, height: 1920, window: look.window) != nil)
        }
        #expect(PictureFrame.window(of: URL.temporaryDirectory.appending(path: "A.mp4")) == nil)
        #expect(PictureFrame.window(of: URL.temporaryDirectory.appending(path: "A.saved.mp4")) == nil)
    }

    @Test func purchaseOpensProAndARefundClosesIt() async throws {
        let session = try SKTestSession(configurationFileNamed: "Pro")
        session.disableDialogs = true
        session.clearTransactions()
        defer { session.clearTransactions() }
        let pro = Pro(isOwned: false)
        // The test store needs a moment to take over from the real one.
        for _ in 0..<100 where pro.product == nil {
            await pro.load()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(pro.price == "$9.99")
        let transaction = try await session.buyProduct(identifier: Pro.id)
        for _ in 0..<100 where !pro.isOwned {
            await pro.refresh()
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(pro.isOwned)
        try session.refundTransaction(identifier: UInt(transaction.id))
        for _ in 0..<40 where pro.isOwned {
            try await Task.sleep(for: .milliseconds(50))
            await pro.refresh()
        }
        #expect(!pro.isOwned)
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
