//
//  SpriteStore.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Metal
import UIKit

/// All effect sprites in one texture array, loaded on first use.
nonisolated final class SpriteStore {
    static let side = 512
    private static let capacity = 64

    let texture: any MTLTexture
    private let queue: any MTLCommandQueue
    private var slices: [String: UInt32] = [:]

    init(device: any MTLDevice, queue: any MTLCommandQueue) throws {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Self.side, height: Self.side, mipmapped: true)
        descriptor.textureType = .type2DArray
        descriptor.arrayLength = Self.capacity
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw RendererError.setup }
        self.texture = texture
        self.queue = queue
    }

    func slices(for names: [String]) throws -> [UInt32] {
        let missing = Set(names).subtracting(slices.keys).sorted()
        for name in missing { try load(name) }
        if !missing.isEmpty { generateMipmaps() }
        return names.map { slices[$0]! }
    }

    private func load(_ name: String) throws {
        guard slices.count < Self.capacity, let image = UIImage(named: name)?.cgImage else { throw RendererError.sprite(name) }
        let slice = slices.count
        let scale = Double(Self.side) / Double(max(image.width, image.height))
        let size = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
        let origin = CGPoint(x: (Double(Self.side) - size.width) / 2, y: (Double(Self.side) - size.height) / 2)
        try withPixels(width: Self.side, height: Self.side) { context in
            context.draw(image, in: CGRect(origin: origin, size: size))
        } use: { bytes, bytesPerRow in
            texture.replace(region: MTLRegionMake2D(0, 0, Self.side, Self.side), mipmapLevel: 0, slice: slice,
                            withBytes: bytes, bytesPerRow: bytesPerRow, bytesPerImage: 0)
        }
        slices[name] = UInt32(slice)
    }

    private func generateMipmaps() {
        guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { return }
        encoder.generateMipmaps(for: texture)
        encoder.endEncoding()
        buffer.commit()
    }
}

/// Draws into premultiplied BGRA memory and hands the bytes over.
nonisolated func withPixels(width: Int, height: Int, draw: (CGContext) -> Void, use: (UnsafeRawPointer, Int) -> Void) throws {
    let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info),
          let data = context.data
    else { throw RendererError.setup }
    context.interpolationQuality = .high
    draw(context)
    use(data, context.bytesPerRow)
}
