//
//  Recordings.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import OSLog

/// Videos stay in this folder until they are saved or discarded, even if the app is closed in the middle of a recording.
nonisolated enum Recordings {
    static let folder = URL.applicationSupportDirectory.appending(path: "Recordings", directoryHint: .isDirectory)

    /// The temporary folder has only copies for saving and sharing. Nothing needs them after a new start.
    static func removeCopies(in folder: URL = .temporaryDirectory) {
        let files = FileManager.default
        for url in (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] { try? files.removeItem(at: url) }
    }

    /// Videos that a closed app could not show, the newest first. An unfinished one ends at its last written fragment.
    @concurrent
    static func leftovers(in folder: URL = folder) async -> [URL] {
        let files = FileManager.default
        let contents = (try? files.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey])) ?? []
        func date(_ url: URL) -> Date { (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
        var videos: [URL] = []
        for url in contents.filter({ $0.pathExtension == "mp4" }).sorted(by: { date($0) > date($1) }) {
            if url.isSavedVideo {
                try? files.removeItem(at: url)
            } else if await isPlayable(url) {
                videos.append(url)
            } else if date(url).timeIntervalSinceNow < -24 * 60 * 60 {
                // The reason may be temporary, so one that does not open gets a day. Nobody else can remove it.
                try? files.removeItem(at: url)
            }
        }
        return videos
    }

    static func isPlayable(_ url: URL) async -> Bool {
        let movie = AVURLAsset(url: url)
        guard let (isPlayable, duration) = try? await movie.load(.isPlayable, .duration), isPlayable, duration.seconds > 0 else { return false }
        return (try? await movie.loadTracks(withMediaType: .video).isEmpty) == false
    }

    /// Free bytes now, and with everything that iOS can clean up. The second number is zero in an extension.
    private static var space: (free: Int64, possible: Int64)? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let values = try? URL(filePath: NSHomeDirectory()).resourceValues(forKeys: keys), let free = values.volumeAvailableCapacity else { return nil }
        return (Int64(free), max(Int64(free), values.volumeAvailableCapacityForImportantUsage ?? 0))
    }

    /// A recording that `mustStop` would end at its first check, after 3 seconds, does not begin.
    static var canStart: Bool { space.map { canStart(free: $0.free, possible: $0.possible) } ?? true }
    static func canStart(free: Int64, possible: Int64) -> Bool { possible > 300_000_000 && !mustStop(free: free) }
    /// What is left is needed for the last seconds and for closing the file.
    static var mustStop: Bool { space.map { mustStop(free: $0.free) } ?? false }
    static func mustStop(free: Int64) -> Bool { free < 100_000_000 }

    /// Asks iOS not to put the app to sleep until the returned semaphore is signalled.
    static func stayAwake() -> DispatchSemaphore {
        let done = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Finishing a recording") { isExpired in
            if isExpired { done.signal() } else { done.wait() }
        }
        return done
    }
}

nonisolated extension URL {
    private static let savedMark = "com.mrmaier.EmotionalCamera.saved"

    /// The whole video is in Photos, so this file can go.
    var isSavedVideo: Bool { getxattr(path(percentEncoded: false), Self.savedMark, nil, 0, 0, 0) >= 0 }
    func markAsSaved() { setxattr(path(percentEncoded: false), Self.savedMark, "1", 1, 0, 0) }
}
