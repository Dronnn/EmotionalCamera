//
//  Resolution.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Sizes of a vertical video by their shorter side.
nonisolated enum Resolution: Int, CaseIterable, Sendable {
    case hd = 720, fullHD = 1080, ultraHD = 2160

    var width: Int { rawValue }
    var height: Int { width * 16 / 9 }
    var title: String { self == .ultraHD ? "4K" : "\(rawValue)p" }

    /// The codec of recordings.
    var codec: AVVideoCodecType { self == .ultraHD ? .hevc : .h264 }

    /// Bits per second at 60 frames per second.
    func bitRate(_ codec: AVVideoCodecType) -> Int {
        let rate = switch self {
        case .hd: 10_000_000
        case .fullHD: 20_000_000
        case .ultraHD: 100_000_000
        }
        return codec == .hevc ? rate * 6 / 10 : rate
    }
}
