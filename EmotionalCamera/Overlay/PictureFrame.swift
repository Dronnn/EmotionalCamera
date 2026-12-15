//
//  PictureFrame.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import Foundation

/// A frame around the whole picture, like a postcard or a painting on a wall.
nonisolated struct PictureFrame: Identifiable, Sendable {
    struct Look: Sendable, Equatable {
        let sprite: String
        /// For the list: the picture itself is as large as a 4K video.
        var thumbnail: String { sprite + "_small" }
        /// The opening for the picture, in shares of the frame's width and height.
        let window: CGRect

        /// The smallest 9:16 picture covering the opening.
        var scene: CGRect {
            let side = max(window.width, window.height)
            return CGRect(x: window.midX - side / 2, y: window.midY - side / 2, width: side, height: side)
        }

        /// Gestures and the selection use whole picture widths.
        func picture(_ placement: Placement) -> Placement {
            let origin = SIMD2(Float(scene.minX), Float(scene.minY) * Renderer.height)
            return Placement(center: origin + placement.center * Float(scene.width),
                             width: placement.width * Float(scene.width), rotation: placement.rotation)
        }

        func contains(_ point: SIMD2<Float>) -> Bool {
            window.contains(CGPoint(x: CGFloat(point.x), y: CGFloat(point.y / Renderer.height)))
        }

        func inScene(_ placement: Placement) -> Placement {
            let x = min(max(CGFloat(placement.center.x), window.minX), window.maxX)
            let y = min(max(CGFloat(placement.center.y / Renderer.height), window.minY), window.maxY)
            return Placement(center: [Float((x - scene.minX) / scene.width), Float((y - scene.minY) / scene.height) * Renderer.height],
                             width: placement.width / Float(scene.width), rotation: placement.rotation)
        }
    }

    let id: String
    let title: LocalizedStringResource
    let looks: [Look]

    /// One frame for any day needs no purchase.
    var isFree: Bool { id == "museum" }

    /// Recordings carry the name of their frame, so that the watermark finds its place later.
    static func window(of recording: URL) -> CGRect? {
        let parts = recording.lastPathComponent.split(separator: ".")
        return parts.count < 3 ? nil : library.lazy.flatMap(\.looks).first { $0.sprite == parts[1] }?.window
    }

    /// The pictures hang between the buttons of the camera, so nothing covers the frames.
    private static let painting = CGRect(x: 200.0 / 1080, y: 310.0 / 1920, width: 680.0 / 1080, height: 1210.0 / 1920)
    private static let oldPhone = CGRect(x: 0.2297, y: 0.2063, width: 0.5406, height: 0.5406)
    private static let newPhone = CGRect(x: 0.2003, y: 0.1768, width: 0.5995, height: 0.5995)

    private init(_ id: String, _ title: LocalizedStringResource, looks: Int) {
        self.init(id: id, title: title, looks: (1...looks).map { Look(sprite: "frame_\(id)_v\($0)", window: Self.painting) })
    }

    private init(id: String, title: LocalizedStringResource, looks: [Look]) {
        (self.id, self.title, self.looks) = (id, title, looks)
    }

    static let library = [
        PictureFrame("museum", "Museum", looks: 3),
        PictureFrame(id: "phone", title: "Phone", looks: [
            Look(sprite: "frame_phone_v1", window: oldPhone), Look(sprite: "frame_phone_v2", window: oldPhone), Look(sprite: "frame_phone_v3", window: newPhone),
        ]),
        PictureFrame("christmas", "Christmas", looks: 3),
        PictureFrame("winter", "Winter", looks: 2),
        PictureFrame("valentines", "Valentine’s Day", looks: 3),
        PictureFrame("spring", "Spring", looks: 2),
        PictureFrame("easter", "Easter", looks: 2),
        PictureFrame("birthday", "Birthday", looks: 2),
        PictureFrame("wedding", "Wedding", looks: 2),
        PictureFrame("autumn", "Autumn", looks: 2),
        PictureFrame("halloween", "Halloween", looks: 2),
    ]
}
