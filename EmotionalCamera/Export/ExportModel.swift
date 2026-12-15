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
    /// The copy that is being written or is ready.
    private var copy: Copy?
    private var written = 0.0
    private var isWaiting = false
    /// From 0 to 1 while the person waits for the copy.
    var progress: Double? { isWaiting ? written : nil }

    private struct Copy {
        let id = UUID()
        let settings: ExportSettings
        let isMarked: Bool
        let task: Task<URL, any Error>
    }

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

    /// Starts writing the copy while the person watches the video, so that saving does not have to wait.
    func prepare(marked: Bool) {
        guard settings != original || marked, copy?.settings != settings || copy?.isMarked != marked else { return }
        removeCopy()
        written = 0
        let settings = settings
        let task = Task { [source] in
            try await MovieExporter.export(source, with: settings, marked: marked) { value in
                Task { @MainActor [weak self] in self?.written = value }
            }
        }
        let new = Copy(settings: settings, isMarked: marked, task: task)
        copy = new
        Task {
            // One that failed, for example in the background, is written again when it is needed.
            if case .failure = await task.result, copy?.id == new.id { copy = nil }
        }
    }

    /// The video with the current settings. Without changes and the watermark it is the recording itself, with no loss of quality.
    func file(marked: Bool) async throws -> URL {
        if settings == original, !marked { return source }
        prepare(marked: marked)
        guard let copy else { return source }
        isWaiting = true
        defer { isWaiting = false }
        let url = try await copy.task.value
        // Cancelled in the last moment: the file is being removed.
        guard self.copy?.id == copy.id else { throw CancellationError() }
        return url
    }

    func removeCopy() {
        guard let copy else { return }
        self.copy = nil
        copy.task.cancel()
        Task {
            if let url = try? await copy.task.value { try? FileManager.default.removeItem(at: url) }
        }
    }
}
