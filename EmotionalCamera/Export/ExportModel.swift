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
    /// These settings keep the recorded file as it is.
    private var original = ExportSettings()
    var resolutions: [Resolution] { Resolution.allCases.filter { $0.rawValue <= original.resolution.rawValue } }
    /// A finger is on a handle: the player waits until it is lifted.
    var isTrimming = false
    /// From 0 to 1 while a copy is being written.
    private(set) var progress: Double?
    private var copy: (settings: ExportSettings, isMarked: Bool, url: URL)?
    private var task: Task<URL, any Error>?

    init(source: URL) {
        self.source = source
    }

    func load() async {
        let movie = AVURLAsset(url: source)
        duration = (try? await movie.load(.duration).seconds) ?? 0
        guard original.resolution != .ultraHD, let picture = try? await movie.loadTracks(withMediaType: .video).first,
              let size = try? await picture.load(.naturalSize), Int(size.width) == Resolution.ultraHD.width
        else { return }
        original = ExportSettings(resolution: .ultraHD, format: .hevc)
        settings = original
    }

    /// The video with the current settings. Without changes and the watermark it is the recording itself, with no loss of quality.
    func file(marked: Bool) async throws -> URL {
        if settings == original, !marked { return source }
        if let copy, copy.settings == settings, copy.isMarked == marked { return copy.url }
        removeCopy()
        let settings = settings
        progress = 0
        defer {
            progress = nil
            task = nil
        }
        let task = Task {
            try await MovieExporter.export(source, with: settings, marked: marked) { value in
                Task { @MainActor in
                    if self.progress != nil { self.progress = value }
                }
            }
        }
        self.task = task
        let url = try await task.value
        copy = (settings, marked, url)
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
