//
//  ExportSettings.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// How the finished video is saved or shared.
nonisolated struct ExportSettings: Equatable, Sendable {
    enum Quality: CaseIterable, Sendable {
        case small, medium, high
    }

    enum Format: CaseIterable, Sendable {
        case hevc, h264
    }

    static let frameRates = [24, 30, 60]

    /// Seconds from the start of the recording, nil for the whole video.
    var trim: ClosedRange<Double>?
    var frameRate = 60
    var resolution = Resolution.fullHD
    var quality = Quality.high
    var format = Format.h264

    /// Bits per second of the picture.
    var bitRate: Int {
        let detail: Double = switch quality { case .small: 0.25; case .medium: 0.5; case .high: 1 }
        let rate = Double(resolution.bitRate(format == .hevc ? .hevc : .h264, frameRate: frameRate)) * detail
        return Int(rate)
    }

    static let soundBitRate = 128_000

    /// Size of the file, in bytes.
    func estimatedSize(of duration: Double) -> Int64 {
        let seconds = trim.map { $0.upperBound - $0.lowerBound } ?? duration
        return Int64(seconds * Double(bitRate + Self.soundBitRate) / 8)
    }
}
