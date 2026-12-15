//
//  SpriteStore.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Accelerate
import Metal
import UIKit

/// All effect sprites in one texture array, loaded on first use.
nonisolated final class SpriteStore {
    static let side = 512
    private static let capacity = 64

    let texture: any MTLTexture
    private let queue: any MTLCommandQueue
    private var slices: [Key: UInt32] = [:]

    private struct Key: Hashable {
        var name: String
        var blur: Float
    }

    /// Transparent border on each side, as a share of the texture. Blurred sprites need room to fade out.
    private static func border(blur: Float) -> Float {
        blur > 0 ? 0.16 : 0.015
    }

    /// How much larger the quad must be than the sprite.
    static func outset(blur: Float) -> Float {
        1 / (1 - 2 * border(blur: blur))
    }

    init(device: any MTLDevice, queue: any MTLCommandQueue) throws {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Self.side, height: Self.side, mipmapped: true)
        descriptor.textureType = .type2DArray
        descriptor.arrayLength = Self.capacity
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw RendererError.setup }
        self.texture = texture
        self.queue = queue
    }

    func slices(for names: [String], blur: Float = 0) throws -> [UInt32] {
        let keys = names.map { Key(name: $0, blur: blur) }
        let missing = keys.filter { slices[$0] == nil }
        for key in missing where slices[key] == nil { try load(key) }
        if !missing.isEmpty { generateMipmaps() }
        return keys.map { slices[$0]! }
    }

    private func load(_ key: Key) throws {
        guard slices.count < Self.capacity, let image = UIImage(named: key.name)?.cgImage else { throw RendererError.sprite(key.name) }
        let slice = slices.count
        let content = Double(Self.side) / Double(Self.outset(blur: key.blur))
        let scale = content / Double(max(image.width, image.height))
        let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        let origin = CGPoint(x: (Double(Self.side) - size.width) / 2, y: (Double(Self.side) - size.height) / 2)
        try withPixels(width: Self.side, height: Self.side) { context in
            context.draw(image, in: CGRect(origin: origin, size: size))
        } use: { bytes, bytesPerRow in
            if key.blur > 0 { Self.blur(bytes, bytesPerRow: bytesPerRow, sigma: Double(key.blur) * content) }
            texture.replace(region: MTLRegionMake2D(0, 0, Self.side, Self.side), mipmapLevel: 0, slice: slice,
                            withBytes: bytes, bytesPerRow: bytesPerRow, bytesPerImage: 0)
        }
        slices[key] = UInt32(slice)
    }

    /// Three box passes are visually the same as a Gaussian.
    private static func blur(_ bytes: UnsafeMutableRawPointer, bytesPerRow: Int, sigma: Double) {
        let kernel = UInt32((4 * sigma * sigma + 1).squareRoot().rounded()) | 1
        var image = vImage_Buffer(data: bytes, height: UInt(side), width: UInt(side), rowBytes: bytesPerRow)
        for _ in 0..<3 {
            guard var copy = try? vImage_Buffer(width: side, height: side, bitsPerPixel: 32) else { return }
            defer { copy.free() }
            vImageBoxConvolve_ARGB8888(&image, &copy, nil, 0, 0, kernel, kernel, [0, 0, 0, 0], vImage_Flags(kvImageBackgroundColorFill))
            vImageCopyBuffer(&copy, &image, 4, vImage_Flags(kvImageNoFlags))
        }
    }

    private func generateMipmaps() {
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { return }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        buffer.commit()
    }
}

/// Draws into premultiplied BGRA memory and hands the bytes over.
nonisolated func withPixels(width: Int, height: Int, draw: (CGContext) -> Void, use: (UnsafeMutableRawPointer, Int) -> Void) throws {
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info),
          let data = context.data
    else { throw RendererError.setup }
    context.interpolationQuality = .high
    draw(context)
    use(data, context.bytesPerRow)
}
