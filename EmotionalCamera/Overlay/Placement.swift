//
//  Placement.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import simd

/// Where a movable layer is. Units are frame widths, the origin is the top left corner, the angle is in radians.
nonisolated struct Placement: Equatable, Sendable {
    var center: SIMD2<Float>
    var width: Float
    var rotation: Float = 0

    /// One step of a gesture: move, turn and scale around the fingers at the same time.
    func moved(by translation: SIMD2<Float>, scaledBy scale: Float, rotatedBy angle: Float, around anchor: SIMD2<Float>,
               widths: ClosedRange<Float>, height: Float) -> Placement {
        let newWidth = min(max(width * scale, widths.lowerBound), widths.upperBound)
        let offset = (center - anchor) * (newWidth / width)
        let c = cos(angle), s = sin(angle)
        let turned = SIMD2(offset.x * c - offset.y * s, offset.x * s + offset.y * c)
        // The centre stays in the frame, so a layer cannot be lost.
        let center = simd_clamp(anchor + turned + translation, [0, 0], [1, height])
        return Placement(center: center, width: newWidth, rotation: rotation + angle)
    }

    /// - Parameter slack: extra room around small layers for fingers.
    func contains(_ point: SIMD2<Float>, aspect: Float, slack: Float = 0) -> Bool {
        let offset = point - center
        let c = cos(-rotation), s = sin(-rotation)
        let local = SIMD2(offset.x * c - offset.y * s, offset.x * s + offset.y * c)
        return abs(local.x) <= width / 2 + slack && abs(local.y) <= width * aspect / 2 + slack
    }
}

nonisolated enum SelfieWindow {
    /// Height divided by width.
    static let aspect: Float = 4.0 / 3
    static let start = Placement(center: [0.74, 0.46], width: 0.36)
    static let widths: ClosedRange<Float> = 0.15...1.2
}
