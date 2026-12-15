//
//  ExportModel.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Observation

/// The finished recording and its copies for saving and sharing.
@Observable
final class ExportModel {
    let source: URL
    private(set) var duration = 0.0
    var settings = ExportSettings()
    /// From 0 to 1 while a copy is being written.
    private(set) var progress: Double?
    private var copy: (settings: ExportSettings, url: URL)?
    private var task: Task<URL, any Error>?

    init(source: URL) {
        self.source = source
    }

    func load() async {
        duration = (try? await AVURLAsset(url: source).load(.duration).seconds) ?? 0
    }

    /// The video with the current settings. Without changes it is the recording itself, with no loss of quality.
    func file() async throws -> URL {
        if settings.keepsOriginal { return source }
        if let copy, copy.settings == settings { return copy.url }
        removeCopy()
        let settings = settings
        progress = 0
        defer {
            progress = nil
            task = nil
        }
        let task = Task {
            try await MovieExporter.export(source, with: settings) { value in
                Task { @MainActor in
                    if self.progress != nil { self.progress = value }
                }
            }
        }
        self.task = task
        let url = try await task.value
        copy = (settings, url)
        return url
    }

    func cancel() {
        task?.cancel()
    }

    func removeCopy() {
        if let copy { try? FileManager.default.removeItem(at: copy.url) }
        copy = nil
    }
}
