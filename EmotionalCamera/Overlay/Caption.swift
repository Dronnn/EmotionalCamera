//
//  Caption.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import UIKit

struct Caption: Equatable {
    var text = ""
    var font = CaptionFont.library[0]
    var color = CaptionColor.library[0]

    /// Draws the text large enough to stay sharp when it is scaled up.
    func image() -> CGImage? {
        let string = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !string.isEmpty else { return nil }
        let size: CGFloat = 150
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let shadow = NSShadow()
        shadow.shadowColor = UIColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = size * 0.07
        shadow.shadowOffset = CGSize(width: 0, height: size * 0.02)
        let line = NSAttributedString(string: string, attributes: [
            .font: font.uiFont(size: size), .foregroundColor: color.uiColor, .paragraphStyle: paragraph, .shadow: shadow,
        ])
        let limit = CGSize(width: 1400, height: 2400)
        let bounds = line.boundingRect(with: limit, options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        // Script fonts draw outside their line box.
        let margin = size * 0.35
        let canvas = CGSize(width: ceil(bounds.width) + margin * 2, height: ceil(bounds.height) + margin * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            line.draw(with: CGRect(x: margin, y: margin, width: ceil(bounds.width), height: ceil(bounds.height)),
                      options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        }.cgImage
    }
}

/// Fonts that come with iOS and have Cyrillic letters.
nonisolated struct CaptionFont: Identifiable, Equatable, Sendable {
    let id: String
    let title: String

    static let library = [
        CaptionFont(id: "SnellRoundhand-Bold", title: "Snell"),
        CaptionFont(id: "Noteworthy-Bold", title: "Note"),
        CaptionFont(id: "BradleyHandITCTT-Bold", title: "Hand"),
        CaptionFont(id: "SavoyeLetPlain", title: "Savoye"),
        CaptionFont(id: "MarkerFelt-Wide", title: "Marker"),
        CaptionFont(id: "ChalkboardSE-Bold", title: "Chalk"),
        CaptionFont(id: "Cochin-BoldItalic", title: "Cochin"),
        CaptionFont(id: "Baskerville-SemiBoldItalic", title: "Serif"),
        CaptionFont(id: "Impact", title: "Impact"),
        CaptionFont(id: "AmericanTypewriter-Bold", title: "Type"),
        CaptionFont(id: "Copperplate-Bold", title: "Copper"),
        CaptionFont(id: "DINCondensed-Bold", title: "DIN"),
    ]

    func uiFont(size: CGFloat) -> UIFont {
        UIFont(name: id, size: size) ?? .systemFont(ofSize: size, weight: .bold)
    }
}

struct CaptionColor: Identifiable, Equatable {
    let id: String
    let uiColor: UIColor

    static let library = [
        CaptionColor(id: "Ivory", uiColor: UIColor(red: 1, green: 0.957, blue: 0.894, alpha: 1)),
        CaptionColor(id: "White", uiColor: .white),
        CaptionColor(id: "Blush", uiColor: UIColor(red: 0.957, green: 0.71, blue: 0.769, alpha: 1)),
        CaptionColor(id: "Red", uiColor: UIColor(red: 0.886, green: 0.231, blue: 0.306, alpha: 1)),
        CaptionColor(id: "Gold", uiColor: UIColor(red: 0.91, green: 0.749, blue: 0.4, alpha: 1)),
        CaptionColor(id: "Mint", uiColor: UIColor(red: 0.667, green: 0.886, blue: 0.784, alpha: 1)),
        CaptionColor(id: "Sky", uiColor: UIColor(red: 0.6, green: 0.78, blue: 0.965, alpha: 1)),
        CaptionColor(id: "Lilac", uiColor: UIColor(red: 0.776, green: 0.702, blue: 0.949, alpha: 1)),
        CaptionColor(id: "Black", uiColor: UIColor(white: 0.08, alpha: 1)),
    ]
}
