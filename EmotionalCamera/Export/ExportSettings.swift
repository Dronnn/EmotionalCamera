//
//  ExportSettings.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// How the finished video is saved or shared. The start values keep the recorded file as it is.
nonisolated struct ExportSettings: Equatable, Sendable {
    enum Resolution: Int, CaseIterable, Sendable {
        case hd = 720, fullHD = 1080
    }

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

    var keepsOriginal: Bool { self == ExportSettings() }

    var size: (width: Int, height: Int) { (resolution.rawValue, resolution.rawValue * 16 / 9) }

    /// Bits per second of the picture.
    var bitRate: Int {
        let frames: Double = switch frameRate { case 24: 0.5; case 30: 0.6; default: 1 }
        let detail: Double = switch quality { case .small: 0.25; case .medium: 0.5; case .high: 1 }
        let rate = Double(RecordingResolution.fullHD.bitRate) * frames * detail * (resolution == .hd ? 0.5 : 1) * (format == .hevc ? 0.6 : 1)
        return Int(rate)
    }

    static let soundBitRate = 128_000

    /// Size of the file, in bytes.
    func estimatedSize(of duration: Double) -> Int64 {
        let seconds = trim.map { $0.upperBound - $0.lowerBound } ?? duration
        return Int64(seconds * Double(bitRate + Self.soundBitRate) / 8)
    }
}
