//
//  Effect.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

/// Each look of an effect has its own emitters.
nonisolated struct Effect: Identifiable, Sendable {
    let id: String
    let title: LocalizedStringResource
    let looks: [Look]

    struct Look: Sendable {
        /// Sprite shown in the picker.
        let cover: String
        let emitters: [Emitter]
    }
}

/// A group of sprites that moves by one mechanic.
/// Distances are in frame widths, speeds in frame widths per second. `y` grows downwards.
nonisolated struct Emitter: Sendable {
    enum Mechanic: Sendable {
        /// Wind-blown fall or rise over the whole frame.
        case fall
        /// Shells that open one after another and fade.
        case firework
        /// Real fireworks: every spark flies on its own. Needs no sprites.
        case show([FireworkKind])
        /// Decorations along the top edge.
        case garland, retro, flags, fir, icicles
        /// Trees at both sides. The picture is too large for a sprite.
        case trees(picture: String)
        case candles
        case bell(Bell.Kind)
        /// One object at a fixed place.
        case prop(x: Float, y: Float)
    }

    var mechanic: Mechanic = .fall
    var sprites: [String] = []
    var count = 1
    var seed: UInt64 = 1
    /// 0 is far away, 1 is at the lens. Sprites below `subjectDepth` pass behind the subject.
    /// An emitter at 0...0 is the backdrop: the sliders don't change it.
    var depth: ClosedRange<Float>
    /// How far a sprite travels towards the viewer and back.
    var depthSway: Float = 0
    /// Size and speed at both ends of `depth`.
    var size: ClosedRange<Float>
    var speed: ClosedRange<Float> = 0...0
    var rises = false
    /// Sideways travel per frame width of vertical travel.
    var drift: Float = 0
    var hasGlow = false
    var sway: Float = 0
    /// Degrees per second.
    var spin: Float = 0
    /// Turns per second around the vertical axis.
    var flip: Float = 0
    /// Narrowest width while flipping.
    var flipFloor: Float = 0.2
    var tilt: Float = 180
    /// Softness of sprites close to the lens, as a share of their size. 0.05 is a strong blur.
    var blur: Float = 0
    var opacity: Float = 1
    var isLight = false
    /// Darkens the background. It fades out smoothly around the subject.
    var isVeil = false
    /// Flat sprites are drawn over everything and ignore the subject.
    var isFlat = false
    /// Fireworks make their own sound.
    var sound: Soundtrack.Ambience?

    static let subjectDepth: Float = 0.5

    var isBackdrop: Bool { depth.upperBound == 0 }
}

/// The sliders. They act on all active effects at once.
nonisolated struct EffectTuning: Equatable, Sendable {
    /// Share of the sprites to show, 0...1.
    var amount: Float = 0.7
    /// Size multiplier.
    var size: Float = 1
    /// -1: everything behind the subject, 0: as designed, 1: everything in front.
    var depth: Float = 0
    /// Loudness of the effects in the video, 0...1. The voice is not changed.
    var sound: Float = 0
    /// Multiplier of the effect clock. 1 is the normal speed.
    var speed: Float = 1

    static let amounts: ClosedRange<Float> = 0.15...1
    static let sizes: ClosedRange<Float> = 0.5...2
    static let depths: ClosedRange<Float> = -1...1
    static let sounds: ClosedRange<Float> = 0...1
    static let speeds: ClosedRange<Float> = 0.25...2
}
