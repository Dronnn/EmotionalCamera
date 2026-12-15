//
//  LockedVideos.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation
import LockedCameraCapture
import OSLog

/// The activity and its session folder can arrive in either order.
struct LockedVideos {
    var requested: String?
    var videos: [URL] = []

    var next: URL? {
        if let requested { return videos.first { $0.lastPathComponent == requested } }
        return videos.first { !$0.lastPathComponent.hasSuffix(".saved.mp4") }
    }

    /// Only the copy for sharing can go in the temporary directory.
    @concurrent
    static func collect(_ folders: [URL], includePrevious: Bool) async -> [URL] {
        let storage = URL.applicationSupportDirectory.appending(path: "LockedVideos", directoryHint: .isDirectory)
        let files = FileManager.default
        var imported: [URL] = []
        do {
            try files.createDirectory(at: storage, withIntermediateDirectories: true)
            if includePrevious {
                imported = try files.contentsOfDirectory(at: storage, includingPropertiesForKeys: nil).filter { $0.pathExtension == "mp4" }
            }
        } catch {
            Logger().error("Cannot open the video folder: \(error)")
            return []
        }
        for folder in folders {
            do {
                imported += try moveVideos(from: folder, to: storage, temporary: .temporaryDirectory)
                try await LockedCameraCaptureManager.shared.invalidateSessionContent(at: folder)
            } catch {
                Logger().error("Cannot import a camera session: \(error)")
            }
        }
        return imported
    }

    nonisolated static func moveVideos(from folder: URL, to storage: URL, temporary: URL) throws -> [URL] {
        let files = FileManager.default
        let contents = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return try contents.filter { $0.pathExtension == "mp4" }.map { url in
            let name = url.lastPathComponent
            let destination = name.hasSuffix(".saved.mp4") ? temporary : storage
            let result = destination.appending(path: name)
            try files.moveItem(at: url, to: result)
            return result
        }
    }
}
