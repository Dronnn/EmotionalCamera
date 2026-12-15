//
//  SpriteStore.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Accelerate
import CoreGraphics
import Metal
import Pictures
import UIKit

/// All effect sprites in one texture array, loaded on first use.
nonisolated final class SpriteStore {
    static let side = 512
    static let capacity = 64

    let texture: any MTLTexture
    private let queue: any MTLCommandQueue
    private(set) var slices: [Key: UInt32] = [:]

    /// The large picture of the trees. Without a texture the loaded one stays.
    struct Tree {
        let name: String
        let texture: (any MTLTexture)?
    }

    struct Key: Hashable, Sendable {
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
        descriptor.storageMode = .private
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor) else { throw RendererError.setup }
        self.texture = texture
        self.queue = queue
    }

    /// Only the loader writes the staging texture. It hands it over with the new fields.
    struct Update {
        let fields: [ParticleField]
        let slices: [Key: UInt32]
        let uploads: [UInt32]
        let staging: (any MTLTexture)?
        let tree: Tree?
    }

    /// Keep sets of matching parts together. Give each shower one kind before adding more.
    static func allocation(for emitters: [Emitter], keeping previous: [Key: UInt32]) -> [Key: UInt32] {
        var keys: [Key] = []
        func take(_ name: String, _ blur: Float) {
            let key = Key(name: name, blur: blur)
            if keys.count < capacity, !keys.contains(key) { keys.append(key) }
        }
        for emitter in emitters {
            switch emitter.mechanic {
            case .fall, .firework:
                if emitter.hasGlow, let glow = emitter.sprites.last { take(glow, emitter.blur) }
            default:
                for name in emitter.sprites { take(name, emitter.blur) }
            }
        }
        var index = 0
        while keys.count < capacity {
            var found = false
            for emitter in emitters where index < emitter.sprites.count {
                take(emitter.sprites[index], emitter.blur)
                found = true
            }
            if !found { break }
            index += 1
        }
        var result = previous.filter { keys.contains($0.key) }
        let used = Set(result.values)
        var free = (0..<UInt32(capacity)).filter { !used.contains($0) }.makeIterator()
        for key in keys where result[key] == nil { result[key] = free.next() }
        return result
    }

    static func prepare(_ emitters: [Emitter], keeping previous: [Key: UInt32], loadedTree: String?, queue: any MTLCommandQueue) throws -> Update {
        let slices = allocation(for: emitters, keeping: previous)
        let fields = emitters.compactMap { emitter -> ParticleField? in
            let indices = emitter.sprites.compactMap { slices[Key(name: $0, blur: emitter.blur)] }
            switch emitter.mechanic {
            case .fall, .firework:
                guard indices.count > (emitter.hasGlow ? 1 : 0) else { return nil }
            case .show: break
            default:
                guard !indices.isEmpty, indices.count == emitter.sprites.count else { return nil }
            }
            return ParticleField(emitter, slices: indices, height: Renderer.height)
        }
        let tree = try emitters.lazy.compactMap { if case let .trees(picture) = $0.mechanic { picture } else { nil } }.first.map { name in
            if name == loadedTree { return Tree(name: name, texture: nil) }
            guard let image = UIImage(named: name, in: .pictures, with: nil)?.cgImage else { throw RendererError.sprite(name) }
            return Tree(name: name, texture: try Renderer.makeTexture(width: image.width, height: image.height, queue: queue) { $0.draw(image, in: $1) })
        }
        let missing = slices.filter { previous[$0.key] == nil }
        guard !missing.isEmpty else { return Update(fields: fields, slices: slices, uploads: [], staging: nil, tree: tree) }
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: side, height: side, mipmapped: true)
        descriptor.textureType = .type2DArray
        descriptor.arrayLength = missing.count
        descriptor.storageMode = .shared
        guard let staging = queue.device.makeTexture(descriptor: descriptor) else { throw RendererError.setup }
        var uploads: [UInt32] = []
        for (key, slice) in missing {
            try Task.checkCancellation()
            try autoreleasepool { try load(key, into: staging, at: uploads.count) }
            uploads.append(slice)
        }
        return Update(fields: fields, slices: slices, uploads: uploads, staging: staging, tree: tree)
    }

    /// The same queue reads and replaces slices. Earlier frames finish with their old pixels.
    func apply(_ update: Update) throws {
        if let staging = update.staging {
            guard let buffer = queue.makeCommandBuffer(), let encoder = buffer.makeBlitCommandEncoder() else { throw RendererError.setup }
            encoder.generateMipmaps(for: staging)
            for (index, slice) in update.uploads.enumerated() {
                encoder.copy(from: staging, sourceSlice: index, sourceLevel: 0, to: texture, destinationSlice: Int(slice),
                             destinationLevel: 0, sliceCount: 1, levelCount: texture.mipmapLevelCount)
            }
            encoder.endEncoding()
            buffer.commit()
        }
        slices = update.slices
    }

    private static func load(_ key: Key, into texture: any MTLTexture, at slice: Int) throws {
        guard let image = UIImage(named: key.name, in: .pictures, with: nil)?.cgImage else { throw RendererError.sprite(key.name) }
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
    }

    /// Three box passes are visually the same as a Gaussian.
    private static func blur(_ bytes: UnsafeMutableRawPointer, bytesPerRow: Int, sigma: Double) {
        let kernel = UInt32((4 * sigma * sigma + 1).squareRoot().rounded()) | 1
        var image = vImage_Buffer(data: bytes, height: UInt(side), width: UInt(side), rowBytes: bytesPerRow)
        guard var copy = try? vImage_Buffer(width: side, height: side, bitsPerPixel: 32) else { return }
        defer { copy.free() }
        let flags = vImage_Flags(kvImageBackgroundColorFill)
        vImageBoxConvolve_ARGB8888(&image, &copy, nil, 0, 0, kernel, kernel, [0, 0, 0, 0], flags)
        vImageBoxConvolve_ARGB8888(&copy, &image, nil, 0, 0, kernel, kernel, [0, 0, 0, 0], flags)
        vImageBoxConvolve_ARGB8888(&image, &copy, nil, 0, 0, kernel, kernel, [0, 0, 0, 0], flags)
        vImageCopyBuffer(&copy, &image, 4, vImage_Flags(kvImageNoFlags))
    }
}

/// Serial so even rapid look changes have only one set of images being decoded.
actor SpriteLoader {
    func border(_ look: PictureFrame.Look, width: Int, height: Int, queue: any MTLCommandQueue) throws -> sending Renderer.Border {
        try Task.checkCancellation()
        guard let image = UIImage(named: look.sprite, in: .pictures, with: nil) else { throw RendererError.sprite(look.sprite) }
        let texture = try Renderer.makeTexture(width: width, height: height, queue: queue) { context, rect in
            context.translateBy(x: 0, y: rect.height)
            context.scaleBy(x: 1, y: -1)
            UIGraphicsPushContext(context)
            image.draw(in: rect)
            UIGraphicsPopContext()
        }
        return Renderer.Border(look: look, texture: texture)
    }

    func prepare(_ emitters: [Emitter], keeping slices: [SpriteStore.Key: UInt32], loadedTree: String?, queue: any MTLCommandQueue) throws -> sending SpriteStore.Update {
        try Task.checkCancellation()
        return try SpriteStore.prepare(emitters, keeping: slices, loadedTree: loadedTree, queue: queue)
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
