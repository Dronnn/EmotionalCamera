//
//  RecordingsTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Testing
@testable import EmotionalCamera

/// Whatever was recorded has to be found again.
struct RecordingsTests {
    private let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)

    private func write(_ seconds: Double, to url: URL) async throws -> MovieWriter {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let writer = try MovieWriter(url: url, resolution: .fullHD, audioSettings: nil)
        writer.startSessionIfNeeded(at: .zero)
        let frame = try makeBuffer(width: 1080, height: 1920) { x, _ in (UInt8(x * 255), 80, 120) }
        for index in 0..<Int(seconds * 60) {
            try writer.append(frame, at: CMTime(value: CMTimeValue(index), timescale: 60))
            try await Task.sleep(for: .milliseconds(8))
        }
        return writer
    }

    @Test func aFullPhoneDoesNotStartWhatItWouldStop() {
        #expect(!Recordings.canStart(free: 50_000_000, possible: 5_000_000_000))
        #expect(!Recordings.canStart(free: 200_000_000, possible: 200_000_000))
        #expect(Recordings.canStart(free: 200_000_000, possible: 5_000_000_000))
    }

    @Test func copiesGoAtTheNextStart() throws {
        let files = FileManager.default, folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: folder.appending(path: "inner"), withIntermediateDirectories: true)
        try Data([1]).write(to: folder.appending(path: "copy.mp4"))
        Recordings.removeCopies(in: folder)
        #expect(try files.contentsOfDirectory(atPath: folder.path()).isEmpty)
        try files.removeItem(at: folder)
    }

    @Test func anUnfinishedRecordingIsFound() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = try await write(5, to: folder.appending(path: "a.mp4"))
        // The same bytes are on the disk when the app is closed at this moment.
        let copy = folder.appending(path: "b.mp4")
        try await Task.sleep(for: .milliseconds(500))
        try FileManager.default.copyItem(at: writer.url, to: copy)
        writer.cancel()
        #expect(await Recordings.leftovers(in: folder).map(\.lastPathComponent) == ["b.mp4"])
        #expect(try await AVURLAsset(url: copy).load(.duration).seconds > 1.9)
    }

    @Test func aFailedWriterKeepsWhatWasWritten() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = try await write(5, to: folder.appending(path: "a.mp4"))
        let frame = try makeBuffer(width: 1080, height: 1920) { _, _ in (0, 0, 0) }
        // Time never goes back in a video: the writer gives up.
        _ = try? writer.append(frame, at: CMTime(value: 1, timescale: 60))
        await #expect(throws: (any Error).self) { try await writer.finish() }
        #expect(await Recordings.isPlayable(writer.url))
    }

    @Test func savedOnesGoAndDamagedOnesWaitForADay() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let saved = folder.appending(path: "saved.mp4"), damaged = folder.appending(path: "damaged.mp4")
        try await write(0.5, to: saved).finish()
        #expect(await Recordings.leftovers(in: folder).count == 1)
        saved.markAsSaved()
        try Data([1, 2, 3]).write(to: damaged)
        #expect(await Recordings.leftovers(in: folder).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: saved.path()))
        #expect(FileManager.default.fileExists(atPath: damaged.path()))
        let old = folder.appending(path: "old.mp4")
        try await write(0.5, to: old).finish()
        for url in [damaged, old] {
            try FileManager.default.setAttributes([.creationDate: Date.now.addingTimeInterval(-90_000)], ofItemAtPath: url.path())
        }
        #expect(await Recordings.leftovers(in: folder).map(\.lastPathComponent) == ["old.mp4"])
        #expect(!FileManager.default.fileExists(atPath: damaged.path()))
    }
}
