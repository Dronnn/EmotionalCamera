//
//  Bell.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import simd

/// A damped pendulum. The picture and the clapper use the same clock.
nonisolated struct Bell: Sendable {
    enum Kind: Int, Sendable {
        case gold, silver, sleigh
    }

    var placement = Placement(center: [0.69, 0.48], width: 0.32)
    private(set) var time: Double
    private var angle: Float = 0
    private var velocity: Float = 2
    private static let frequency: Float = 6.4
    private static let damping: Float = 0.72

    init(at time: Double) {
        self.time = time
    }

    private func state(at moment: Double) -> (angle: Float, velocity: Float) {
        let t = Float(max(0, moment - time)), w = Self.frequency, d = Self.damping
        let a = angle, b = (velocity + d * a) / w
        let c = cos(w * t), s = sin(w * t), decay = exp(-d * t)
        let position = (a * c + b * s) * decay
        return (position, w * (b * c - a * s) * decay - d * position)
    }

    /// The hook moves first. The bell lags behind it.
    mutating func move(to target: Placement, at moment: Double) {
        let displacement = (target.center.x - placement.center.x) / placement.width
        let state = state(at: moment)
        angle = min(0.8, max(-0.8, state.angle + displacement * 1.9))
        velocity = state.velocity
        placement = target
        time = moment
    }

    mutating func strike(at moment: Double) {
        let state = state(at: moment)
        angle = state.angle
        velocity = (state.velocity < 0 ? -1 : 1) * min(5, abs(state.velocity) + 3.4)
        time = moment
    }

    func position(at moment: Double) -> Placement {
        let swing = state(at: moment).angle
        let offset = SIMD2(-sin(swing), cos(swing) - 1) * (placement.width * 0.42)
        return Placement(center: placement.center + offset, width: placement.width, rotation: placement.rotation + swing)
    }

    /// Velocity is a damped sinusoid. Its zeros are half a period apart.
    func turns(_ ring: (Double, Float) -> Void) {
        let w = Self.frequency, d = Self.damping
        let slope = w * angle + d * (velocity + d * angle) / w
        var phase = atan2(velocity, slope)
        if phase <= 0 { phase += .pi }
        while phase < 12 * .pi {
            let moment = time + Double(phase / w)
            let amplitude = abs(state(at: moment).angle)
            guard amplitude > 0.018 else { break }
            ring(moment, min(0.5, amplitude * 0.62))
            phase += .pi
        }
    }
}
