//
//  Watermark.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI
import UIKit

/// The name of the app in the picture of the free version, on the camera and in the recording.
nonisolated enum Watermark {
    /// Room for the shadow, in shares of the width of the letters.
    private static let margin: CGFloat = 0.04

    /// - Parameter width: width of the whole picture in pixels.
    static func image(for width: CGFloat) -> CGImage? {
        let letters = width * 0.29
        func text(_ size: CGFloat) -> NSAttributedString {
            let base = UIFont.systemFont(ofSize: size, weight: .semibold)
            let font = base.fontDescriptor.withDesign(.rounded).map { UIFont(descriptor: $0, size: size) } ?? base
            let shadow = NSShadow()
            shadow.shadowColor = UIColor.black.withAlphaComponent(0.45)
            shadow.shadowOffset = CGSize(width: 0, height: size * 0.06)
            shadow.shadowBlurRadius = size * 0.12
            return NSAttributedString(string: "EmotionalCam", attributes: [.font: font, .foregroundColor: UIColor(white: 1, alpha: 0.82), .shadow: shadow])
        }
        let mark = text(100 * letters / text(100).size().width), size = mark.size(), space = letters * margin
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: CGSize(width: ceil(size.width + 2 * space), height: ceil(size.height + 2 * space)), format: format).image { _ in
            mark.draw(at: CGPoint(x: space, y: space))
        }.cgImage
    }

    /// The top left corner, in shares of the picture. With a frame the mark stays inside it.
    /// - Parameter height: height of the mark, also in shares.
    static func origin(in window: CGRect?, height: CGFloat) -> CGPoint {
        let window = window ?? CGRect(x: 0, y: 0, width: 1, height: 1)
        return CGPoint(x: window.minX + 0.05 * window.width - 0.29 * margin, y: min(0.77, window.maxY - 0.015) - height)
    }
}

/// The place of the mark over the camera and the player: the mark itself is a part of the picture. A tap opens the purchase.
struct WatermarkButton: View {
    let window: CGRect?
    let title: LocalizedStringResource
    let tap: () -> Void
    private static let size = Watermark.image(for: 1080).map { CGSize(width: $0.width, height: $0.height) } ?? .zero

    var body: some View {
        GeometryReader { proxy in
            let scale = proxy.size.width / 1080, height = Self.size.height * scale
            let origin = Watermark.origin(in: window, height: height / proxy.size.height)
            Button(action: tap) {
                HStack(spacing: 2) {
                    Color.clear.frame(width: Self.size.width * scale, height: height)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.82))
                        .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                }
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(title))
            .accessibilityIdentifier("watermark")
            .frame(height: height)
            .offset(x: origin.x * proxy.size.width, y: origin.y * proxy.size.height)
        }
    }
}
