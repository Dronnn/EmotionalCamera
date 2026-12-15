//
//  Watermark.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreVideo
import SwiftUI
import UIKit

/// The name of the app over the videos of the free version.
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

    /// Puts the mark on frames of a video while it is saved.
    struct Stamp: Sendable {
        private let left: Int
        private let top: Int
        private let width: Int
        private let height: Int
        /// Luma, two chroma values and coverage, all multiplied by the coverage.
        private let pixels: [SIMD4<Float>]

        init?(width: Int, height: Int, window: CGRect?) {
            guard let image = Watermark.image(for: CGFloat(width)) else { return nil }
            let origin = Watermark.origin(in: window, height: CGFloat(image.height) / CGFloat(height))
            // Two pixels share one chroma value.
            left = Int(origin.x * CGFloat(width)) / 2 * 2
            top = Int(origin.y * CGFloat(height)) / 2 * 2
            let columns = image.width / 2 * 2, rows = image.height / 2 * 2
            self.width = columns
            self.height = rows
            guard left >= 0, top >= 0, left + columns <= width, top + rows <= height else { return nil }
            var pixels = [SIMD4<Float>](repeating: .zero, count: columns * rows)
            do {
                try withPixels(width: image.width, height: image.height) { context in
                    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                } use: { bytes, bytesPerRow in
                    for y in 0..<rows {
                        let row = bytes.advanced(by: y * bytesPerRow).assumingMemoryBound(to: UInt8.self)
                        for x in 0..<columns {
                            // The mark is white with a black shadow, so all three colours are equal.
                            let light = Float(row[x * 4]) / 255, cover = Float(row[x * 4 + 3]) / 255
                            pixels[y * columns + x] = [16 * cover + 219 * light, 128 * cover, 128 * cover, cover]
                        }
                    }
                }
            } catch {
                return nil
            }
            self.pixels = pixels
        }

        /// - Parameter frame: video range, two planes.
        func apply(to frame: CVPixelBuffer) {
            CVPixelBufferLockBaseAddress(frame, [])
            defer { CVPixelBufferUnlockBaseAddress(frame, []) }
            guard let luma = CVPixelBufferGetBaseAddressOfPlane(frame, 0)?.assumingMemoryBound(to: UInt8.self),
                  let chroma = CVPixelBufferGetBaseAddressOfPlane(frame, 1)?.assumingMemoryBound(to: UInt8.self) else { return }
            let lumaRow = CVPixelBufferGetBytesPerRowOfPlane(frame, 0), chromaRow = CVPixelBufferGetBytesPerRowOfPlane(frame, 1)
            pixels.withUnsafeBufferPointer { pixels in
                for y in 0..<height {
                    for x in 0..<width {
                        let mark = pixels[y * width + x], at = (top + y) * lumaRow + left + x
                        luma[at] = UInt8(mark.x + Float(luma[at]) * (1 - mark.w) + 0.5)
                    }
                }
                for y in stride(from: 0, to: height, by: 2) {
                    for x in stride(from: 0, to: width, by: 2) {
                        let i = y * width + x, mark = (pixels[i] + pixels[i + 1] + pixels[i + width] + pixels[i + width + 1]) / 4
                        let at = (top + y) / 2 * chromaRow + left + x
                        chroma[at] = UInt8(mark.y + Float(chroma[at]) * (1 - mark.w) + 0.5)
                        chroma[at + 1] = UInt8(mark.z + Float(chroma[at + 1]) * (1 - mark.w) + 0.5)
                    }
                }
            }
        }
    }
}

/// The same mark over the player. A tap opens the purchase.
struct WatermarkView: View {
    let window: CGRect?
    var tap: (() -> Void)?
    private static let image = Watermark.image(for: 1080)

    var body: some View {
        GeometryReader { proxy in
            if let image = Self.image {
                let scale = proxy.size.width / 1080, height = CGFloat(image.height) * scale
                let origin = Watermark.origin(in: window, height: height / proxy.size.height)
                let mark = Image(decorative: image, scale: 1).resizable().frame(width: CGFloat(image.width) * scale, height: height)
                Group {
                    if let tap {
                        Button(action: tap) {
                            HStack(spacing: 2) {
                                mark
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(.white.opacity(0.82))
                                    .shadow(color: .black.opacity(0.45), radius: 2, y: 1)
                            }
                            .frame(minHeight: 44)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Remove watermark"))
                        .accessibilityIdentifier("watermark")
                    } else {
                        mark.allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .frame(height: height)
                .offset(x: origin.x * proxy.size.width, y: origin.y * proxy.size.height)
            }
        }
    }
}
