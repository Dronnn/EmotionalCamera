//
//  PictureFile.swift
//  Pictures
//
//  Created by Andrew Maier on 16.12.2026.
//

import SwiftUI
import UIKit

/// Most pictures are data sets: Xcode puts such a file into the app as it is.
/// From an image set it makes a bitmap for every screen scale, which was four times larger.
public nonisolated enum PictureFile {
    /// The whole picture. A drawing is rendered with the given longer side in pixels.
    public static func image(_ name: String, side: CGFloat) -> UIImage? {
        guard let data = NSDataAsset(name: name, bundle: .pictures)?.data else {
            return UIImage(named: name, in: .pictures, with: nil)
        }
        guard data.starts(with: Array("%PDF".utf8)) else { return UIImage(data: data) }
        guard let provider = CGDataProvider(data: data as CFData), let page = CGPDFDocument(provider)?.page(at: 1) else { return nil }
        let box = page.getBoxRect(.mediaBox), scale = side / max(box.width, box.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: box.width * scale, height: box.height * scale), format: format).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: 0, y: box.height * scale)
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -box.minX, y: -box.minY)
            context.drawPDFPage(page)
        }
    }

    /// Decoded tiles. The system empties the cache when memory is short.
    fileprivate nonisolated(unsafe) static let tiles = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 40 << 20
        return cache
    }()

    fileprivate static func key(_ name: String, _ side: CGFloat) -> NSString { "\(name) \(Int(side))" as NSString }

    /// Another view may have prepared the same tile a moment ago: then it comes from the cache.
    @concurrent
    public static func tile(_ name: String, side: CGFloat) async -> UIImage? {
        if let ready = tiles.object(forKey: key(name, side)) { return ready }
        guard !Task.isCancelled, let image = image(name, side: side) else { return nil }
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, side / max(pixels.width, pixels.height))
        let size = CGSize(width: pixels.width * scale / image.scale, height: pixels.height * scale / image.scale)
        guard let tile = scale < 1 ? image.preparingThumbnail(of: size) : image.preparingForDisplay() else { return nil }
        tiles.setObject(tile, forKey: key(name, side), cost: Int(pixels.width * scale * pixels.height * scale * 4))
        return tile
    }
}

/// A small picture that fits its frame. It is prepared in the background, so scrolling never waits for it.
public struct PictureView: View {
    private let name: String
    private let side: CGFloat
    @State private var loaded: UIImage?
    @Environment(\.displayScale) private var scale

    /// The side is the longer one, in points.
    public init(_ name: String, side: CGFloat = 96) {
        self.name = name
        self.side = side
    }

    public var body: some View {
        Color.clear
            .overlay {
                if let image = PictureFile.tiles.object(forKey: PictureFile.key(name, side * scale)) ?? loaded {
                    Image(uiImage: image).resizable().scaledToFit()
                }
            }
            .task(id: name) {
                let tile = await PictureFile.tile(name, side: side * scale)
                if !Task.isCancelled { loaded = tile }
            }
    }
}
