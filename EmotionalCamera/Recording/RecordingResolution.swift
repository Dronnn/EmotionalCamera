//
//  RecordingResolution.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

nonisolated enum RecordingResolution: Int, Sendable {
    case fullHD = 1080, ultraHD = 2160

    var width: Int { rawValue }
    var height: Int { width * 16 / 9 }
    var bitRate: Int { self == .ultraHD ? 44_000_000 : 20_000_000 }
    var codec: AVVideoCodecType { self == .ultraHD ? .hevc : .h264 }

    /// The fastest supported rate up to 60 fps.
    static func frameRate(minimum: Double, maximum: Double) -> Double? {
        let rate = min(60, maximum)
        return rate >= max(30, minimum) ? rate : nil
    }
}
