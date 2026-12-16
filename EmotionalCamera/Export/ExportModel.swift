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
    var frameRates: [Int] { ExportSettings.frameRates.filter { $0 <= original.frameRate } }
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
        let task: Task<URL, any Error>
    }

    init(source: URL) {
        self.source = source
    }

    func load() async {
        let movie = AVURLAsset(url: source)
        duration = (try? await movie.load(.duration).seconds) ?? 0
        guard let picture = try? await movie.loadTracks(withMediaType: .video).first else { return }
        var detected = ExportSettings()
        detected.frameRate = await MovieExporter.sourceRate(of: picture)
        if let size = try? await picture.load(.naturalSize), Int(size.width) == Resolution.ultraHD.width {
            detected.resolution = .ultraHD
            detected.format = .hevc
        }
        guard detected != original else { return }
        original = detected
        settings = original
    }

    /// The video with the current settings. Without changes it is the recording itself: nothing is encoded again.
    func file() async throws -> URL {
        if settings == original { return source }
        let copy = currentCopy()
        isWaiting = true
        defer { isWaiting = false }
        let url = try await copy.task.value
        // Cancelled in the last moment: the file is being removed.
        guard self.copy?.id == copy.id else { throw CancellationError() }
        return url
    }

    private func currentCopy() -> Copy {
        if let copy, copy.settings == settings { return copy }
        removeCopy()
        written = 0
        let task = Task { [source, settings] in
            try await MovieExporter.export(source, with: settings) { value in
                Task { @MainActor [weak self] in self?.written = value }
            }
        }
        let new = Copy(settings: settings, task: task)
        copy = new
        Task {
            // One that failed, for example in the background, is written again when it is needed.
            if case .failure = await task.result, copy?.id == new.id { copy = nil }
        }
        return new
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
