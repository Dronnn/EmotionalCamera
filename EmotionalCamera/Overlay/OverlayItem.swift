//
//  OverlayItem.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import Foundation

/// A sticker or a caption in the frame.
struct OverlayItem: Identifiable {
    enum Content: Equatable {
        case sticker(id: String, look: Int)
        case text(Caption)
    }

    let id = UUID()
    var content: Content
    var image: CGImage
    var placement: Placement
    /// Changes when the image does, so the engine knows when to load it again.
    var version = 0

    var aspect: Float { Float(image.height) / Float(image.width) }

    static let widths: ClosedRange<Float> = 0.06...2.5
}

/// What the engine needs to draw an item.
nonisolated struct OverlayLayer: Sendable {
    struct Key: Hashable, Sendable {
        var id: UUID
        var version: Int
    }

    var key: Key
    var image: CGImage
    var placement: Placement
}
