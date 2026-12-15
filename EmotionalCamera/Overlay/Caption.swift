//
//  Caption.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import UIKit

struct Caption: Equatable {
    var text = ""
    var font = CaptionFont.library[0]
    var color = CaptionColor.library[0]
    /// 0 is the thinnest, 1 the boldest.
    var weight: Double = 0.35

    /// Most script fonts have one weight, so a stroke of the same colour makes the letters thicker.
    func attributes(size: CGFloat) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = size * 0.07
        shadow.shadowOffset = CGSize(width: 0, height: size * 0.02)
        return [
            .font: font.uiFont(size: size), .foregroundColor: color.uiColor, .paragraphStyle: paragraph, .shadow: shadow,
            // In percent of the font size; negative means stroke and fill.
            .strokeColor: color.uiColor, .strokeWidth: -weight * 9,
        ]
    }

    /// Draws the text large enough to stay sharp when it is scaled up.
    func image() -> CGImage? {
        let string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !string.isEmpty else { return nil }
        let size: CGFloat = 150
        let line = NSAttributedString(string: string, attributes: attributes(size: size))
        let limit = CGSize(width: 1400, height: 2400)
        let bounds = line.boundingRect(with: limit, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        // Script fonts draw outside their line box.
        let margin = size * 0.35
        let canvas = CGSize(width: ceil(bounds.width) + margin * 2, height: ceil(bounds.height) + margin * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            line.draw(with: CGRect(x: margin, y: margin, width: ceil(bounds.width), height: ceil(bounds.height)),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }.cgImage
        return image.flatMap { Self.trimmed($0, border: Int(size * 0.14)) }
    }

    /// Cuts the empty space, so the selection follows the letters.
    private static func trimmed(_ image: CGImage, border: Int) -> CGImage? {
        var left = image.width, right = 0, top = image.height, bottom = 0
        try? withPixels(width: image.width, height: image.height) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        } use: { bytes, bytesPerRow in
            for y in stride(from: 0, to: image.height, by: 2) {
                let row = bytes.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
                // The shadow may fade beyond the border.
                for x in stride(from: 0, to: image.width, by: 2) where row[x * 4 + 3] > 130 {
                    (left, right, top, bottom) = (min(left, x), max(right, x), min(top, y), max(bottom, y))
                }
            }
        }
        guard left < right, top < bottom else { return image }
        return image.cropping(to: CGRect(x: left - border, y: top - border, width: right - left + 2 * border, height: bottom - top + 2 * border))
    }
}

/// Fonts that come with iOS and have Cyrillic letters.
nonisolated struct CaptionFont: Identifiable, Equatable, Sendable {
    let id: String
    let title: String

    static let library = [
        CaptionFont(id: "GreatVibes-Regular", title: "Vibes"),
        CaptionFont(id: "Caveat-Regular", title: "Caveat"),
        CaptionFont(id: "MarckScript-Regular", title: "Marck"),
        CaptionFont(id: "Pacifico-Regular", title: "Pacifico"),
        CaptionFont(id: "BadScript-Regular", title: "Script"),
        CaptionFont(id: "Comfortaa-Light", title: "Round"),
        CaptionFont(id: "SnellRoundhand", title: "Snell"),
        CaptionFont(id: "Noteworthy-Light", title: "Note"),
        CaptionFont(id: "BradleyHandITCTT-Bold", title: "Hand"),
        CaptionFont(id: "SavoyeLetPlain", title: "Savoye"),
        CaptionFont(id: "MarkerFelt-Thin", title: "Marker"),
        CaptionFont(id: "ChalkboardSE-Light", title: "Chalk"),
        CaptionFont(id: "Cochin-Italic", title: "Cochin"),
        CaptionFont(id: "Baskerville-Italic", title: "Serif"),
        CaptionFont(id: "Impact", title: "Impact"),
        CaptionFont(id: "AmericanTypewriter-Light", title: "Type"),
        CaptionFont(id: "Copperplate-Light", title: "Copper"),
        CaptionFont(id: "DINCondensed-Bold", title: "DIN"),
    ]

    var isFree: Bool { Self.library.prefix(5).contains(self) }

    /// Free fonts with Cyrillic letters that come with the app.
    private static let registered: Void = {
        for url in Bundle.pictures.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    func uiFont(size: CGFloat) -> UIFont {
        _ = Self.registered
        return UIFont(name: id, size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }
}

struct CaptionColor: Identifiable, Equatable {
    let id: String
    let title: LocalizedStringResource
    let uiColor: UIColor

    static let library = [
        CaptionColor(id: "ivory", title: "Ivory", uiColor: UIColor(red: 1, green: 0.957, blue: 0.894, alpha: 1)),
        CaptionColor(id: "white", title: "White", uiColor: .white),
        CaptionColor(id: "blush", title: "Blush", uiColor: UIColor(red: 0.957, green: 0.71, blue: 0.769, alpha: 1)),
        CaptionColor(id: "red", title: "Red", uiColor: UIColor(red: 0.886, green: 0.231, blue: 0.306, alpha: 1)),
        CaptionColor(id: "gold", title: "Gold", uiColor: UIColor(red: 0.91, green: 0.749, blue: 0.4, alpha: 1)),
        CaptionColor(id: "mint", title: "Mint", uiColor: UIColor(red: 0.667, green: 0.886, blue: 0.784, alpha: 1)),
        CaptionColor(id: "sky", title: "Sky", uiColor: UIColor(red: 0.6, green: 0.78, blue: 0.965, alpha: 1)),
        CaptionColor(id: "lilac", title: "Lilac", uiColor: UIColor(red: 0.776, green: 0.702, blue: 0.949, alpha: 1)),
        CaptionColor(id: "black", title: "Black", uiColor: UIColor(white: 0.08, alpha: 1)),
    ]
}
