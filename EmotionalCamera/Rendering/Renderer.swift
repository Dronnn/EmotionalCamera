//
//  Renderer.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import CoreVideo
import Metal

nonisolated enum RendererError: Error {
    case setup
    case sprite(String)
}

/// Composites one frame: camera, far sprites, subject, selfie window, near sprites, flat sprites, overlay items.
/// Not thread-safe: it belongs to the camera engine.
nonisolated final class Renderer {
    static let width = 1080
    static let heightInPixels = 1920
    /// Frame height in frame widths.
    static let height = Float(heightInPixels) / Float(width)

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    private let sprites: SpriteStore
    private let framePipeline: any MTLRenderPipelineState
    private let subjectPipeline: any MTLRenderPipelineState
    private let spritePipeline: any MTLRenderPipelineState
    private let overlayPipeline: any MTLRenderPipelineState
    private let windowPipeline: any MTLRenderPipelineState
    private let veilPipeline: any MTLRenderPipelineState
    private let lightPipeline: any MTLRenderPipelineState
    private let sparkPipeline: any MTLRenderPipelineState
    private let softMaskPipeline: any MTLRenderPipelineState
    private let softMask: any MTLTexture
    /// The soft mask follows the subject over a few frames, so it never jumps.
    private var isSoftMaskFresh = true
    private let textureCache: CVMetalTextureCache
    private var fields: [ParticleField] = []
    private var shows: [(show: FireworkShow, depth: Float)] = []

    private var overlay: [OverlayLayer] = []
    private var overlayTextures: [OverlayLayer.Key: any MTLTexture] = [:]
    var tuning = EffectTuning()

    /// Far sprites need a subject mask.
    var needsSubject: Bool {
        fields.contains { field in
            let emitter = field.emitter
            return !emitter.isFlat && (emitter.isBackdrop || emitter.depth.lowerBound + tuning.depth * 0.55 < Emitter.subjectDepth)
        }
    }

    struct Window {
        var picture: any MTLTexture
        var placement: Placement
    }

    init() throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else {
            throw RendererError.setup
        }
        func pipeline(_ vertex: String, _ fragment: String, averages: Bool = false) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = .bgra8Unorm
            color.isBlendingEnabled = true
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            if averages {
                color.pixelFormat = .r16Float
                color.sourceRGBBlendFactor = .blendColor
                color.destinationRGBBlendFactor = .oneMinusBlendColor
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }
        framePipeline = try pipeline("frameVertex", "frameFragment")
        subjectPipeline = try pipeline("frameVertex", "subjectFragment")
        spritePipeline = try pipeline("spriteVertex", "spriteFragment")
        overlayPipeline = try pipeline("spriteVertex", "overlayFragment")
        windowPipeline = try pipeline("spriteVertex", "windowFragment")
        veilPipeline = try pipeline("spriteVertex", "veilFragment")
        lightPipeline = try pipeline("spriteVertex", "lightFragment")
        sparkPipeline = try pipeline("sparkVertex", "sparkFragment")
        softMaskPipeline = try pipeline("frameVertex", "softMaskFragment", averages: true)
        let soft = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: 68, height: 120, mipmapped: false)
        soft.usage = [.renderTarget, .shaderRead]
        soft.storageMode = .private
        guard let softMask = device.makeTexture(descriptor: soft) else { throw RendererError.setup }
        self.softMask = softMask

        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let cache else { throw RendererError.setup }
        textureCache = cache
        sprites = try SpriteStore(device: device, queue: queue)
        self.device = device
        self.queue = queue
    }

    func setEmitters(_ emitters: [Emitter]) throws {
        shows = emitters.compactMap { emitter in
            guard case let .show(kinds) = emitter.mechanic else { return nil }
            return (FireworkShow(kinds: kinds, seed: emitter.seed), emitter.depth.lowerBound)
        }
        fields = try emitters.map { ParticleField($0, slices: try sprites.slices(for: $0.sprites, blur: $0.blur), height: Self.height) }
    }

    /// Images are loaded once; moving a layer only changes its placement.
    func setOverlay(_ layers: [OverlayLayer]) {
        overlay = layers
        let keys = Set(layers.map(\.key))
        overlayTextures = overlayTextures.filter { keys.contains($0.key) }
        for layer in layers where overlayTextures[layer.key] == nil {
            overlayTextures[layer.key] = try? makeTexture(from: layer.image)
        }
    }

    private func makeTexture(from image: CGImage) throws -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: image.width, height: image.height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer() else { return nil }
        try withPixels(width: image.width, height: image.height) { context in
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        } use: { bytes, bytesPerRow in
            texture.replace(region: MTLRegionMake2D(0, 0, image.width, image.height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: bytesPerRow)
        }
        if texture.mipmapLevelCount > 1, let encoder = commands.makeBlitCommandEncoder() {
            encoder.generateMipmaps(for: texture)
            encoder.endEncoding()
        }
        commands.commit()
        return texture
    }

    /// The texture shares memory with the pixel buffer. Keep the returned object until the GPU is done.
    func texture(from buffer: borrowing some CVPixelBufferRepresentable & ~Copyable) -> CVMetalTexture? {
        var texture: CVMetalTexture?
        buffer.withUnsafeBuffer { buffer in
            let format: MTLPixelFormat = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 ? .r8Unorm : .bgra8Unorm
            CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, format, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &texture)
        }
        return texture
    }

    func draw(frame: any MTLTexture, mask: (any MTLTexture)?, time: Double, window: Window? = nil,
              into target: any MTLTexture, using commands: any MTLCommandBuffer) {
        let particles = fields.flatMap { $0.particles(at: time, tuning: tuning) }
        let veils = particles.filter(\.isVeil).map(\.particle)
        let hasLight = !shows.isEmpty || particles.contains { $0.isLight }
        if veils.isEmpty && !hasLight { isSoftMaskFresh = true } else { updateSoftMask(with: mask, using: commands) }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }

        var far: [PlacedParticle] = [], near: [PlacedParticle] = [], flat: [Particle] = [], glow: [Particle] = []
        for placed in particles where !placed.isVeil {
            if placed.isFlat { flat.append(placed.particle) }
            else if placed.depth < Emitter.subjectDepth {
                if placed.isLight { glow.append(placed.particle) } else { far.append(placed) }
            }
            else { near.append(placed) }
        }
        func sorted(_ particles: [PlacedParticle]) -> [Particle] {
            particles.enumerated().sorted { ($0.element.depth, $0.offset) < ($1.element.depth, $1.offset) }.map(\.element.particle)
        }

        encoder.setRenderPipelineState(framePipeline)
        encoder.setFragmentTexture(frame, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        if !veils.isEmpty {
            setSoftMask(isActive: true, target: target, on: encoder)
            draw(veils, pipeline: veilPipeline, with: encoder)
        }
        draw(sorted(far), with: encoder)
        if let mask, !far.isEmpty {
            encoder.setRenderPipelineState(subjectPipeline)
            encoder.setFragmentTexture(frame, index: 0)
            encoder.setFragmentTexture(mask, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        // Light is added after the subject: it fades out around it and has no cut edge.
        setSoftMask(isActive: true, target: target, on: encoder)
        draw(glow, pipeline: lightPipeline, with: encoder)
        for (show, depth) in shows {
            setSoftMask(isActive: depth + tuning.depth * 0.55 < Emitter.subjectDepth, target: target, on: encoder)
            draw(show.shells(at: time, tuning: tuning), at: time, with: encoder)
        }
        if let window {
            var size = SIMD2(window.placement.width, window.placement.width * SelfieWindow.aspect)
            encoder.setRenderPipelineState(windowPipeline)
            encoder.setFragmentTexture(window.picture, index: 0)
            encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
            setInstances([Particle(center: window.placement.center, size: size, rotation: window.placement.rotation)], on: encoder)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
        }
        draw(sorted(near) + flat, with: encoder)

        for layer in overlay {
            guard let texture = overlayTextures[layer.key] else { continue }
            let placement = layer.placement, aspect = Float(texture.height) / Float(texture.width)
            encoder.setRenderPipelineState(overlayPipeline)
            encoder.setFragmentTexture(texture, index: 0)
            setInstances([Particle(center: placement.center, size: [placement.width, placement.width * aspect], rotation: placement.rotation)], on: encoder)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
        }
    }

    /// - Parameter isActive: false for light in front of the subject.
    private func setSoftMask(isActive: Bool, target: any MTLTexture, on encoder: any MTLRenderCommandEncoder) {
        var size = SIMD3(Float(target.width), Float(target.height), isActive ? 1 : 0)
        encoder.setFragmentTexture(softMask, index: 1)
        encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
    }

    private func draw(_ shells: [FireworkShell], at time: Double, with encoder: any MTLRenderCommandEncoder) {
        guard !shells.isEmpty else { return }
        encoder.setRenderPipelineState(sparkPipeline)
        for shell in shells {
            for (part, count) in ShellUniforms.parts(of: shell, at: time) {
                var uniforms = ShellUniforms(shell, part: part, time: time, height: Self.height)
                encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
            }
        }
    }

    private func updateSoftMask(with mask: (any MTLTexture)?, using commands: any MTLCommandBuffer) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = softMask
        pass.colorAttachments[0].loadAction = isSoftMaskFresh ? .clear : .load
        pass.colorAttachments[0].storeAction = .store
        // Without a mask the last one stays until a new one comes.
        guard mask != nil || isSoftMaskFresh, let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        guard let mask else { return }
        let share: Float = isSoftMaskFresh ? 1 : 0.3
        isSoftMaskFresh = false
        encoder.setRenderPipelineState(softMaskPipeline)
        encoder.setBlendColor(red: share, green: share, blue: share, alpha: share)
        encoder.setFragmentTexture(mask, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
    }

    private func draw(_ particles: [Particle], pipeline: (any MTLRenderPipelineState)? = nil, with encoder: any MTLRenderCommandEncoder) {
        guard !particles.isEmpty else { return }
        encoder.setRenderPipelineState(pipeline ?? spritePipeline)
        encoder.setFragmentTexture(sprites.texture, index: 0)
        setInstances(particles, on: encoder)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: particles.count)
    }

    private func setInstances(_ particles: [Particle], on encoder: any MTLRenderCommandEncoder) {
        let length = particles.count * MemoryLayout<Particle>.stride
        if length <= 4096 {
            encoder.setVertexBytes(particles, length: length, index: 0)
        } else {
            encoder.setVertexBuffer(device.makeBuffer(bytes: particles, length: length), offset: 0, index: 0)
        }
        var height = Self.height
        encoder.setVertexBytes(&height, length: MemoryLayout<Float>.size, index: 1)
    }
}

/// One shell as the shader reads it. The layout matches `Shell` in Fireworks.metal.
private nonisolated struct ShellUniforms {
    enum Part: UInt32 {
        case stars, rise, flash, trunk
    }

    var center: SIMD2<Float>
    var age, rise, scale, height: Float
    var seed, part, shape, stars, segments, flags: UInt32
    var speed, spread, drag, gravity, life, trail, width, split: Float
    var from, to: (Float, Float, Float)

    init(_ shell: FireworkShell, part: Part, time: Double, height: Float) {
        let kind = shell.kind
        center = shell.burst
        (age, rise, scale, self.height) = (Float(time - shell.launch) - shell.rise, shell.rise, shell.scale, height)
        (seed, self.part, shape, stars, segments) = (shell.seed, part.rawValue, kind.shape.rawValue, kind.stars, kind.segments)
        flags = (kind.glitters ? 1 : 0) | (kind.blinks ? 2 : 0) | (kind.crackles ? 4 : 0)
        (speed, spread, drag, gravity) = (kind.speed, kind.spread, kind.drag, kind.gravity)
        (life, trail, width, split) = (kind.life, kind.trail, kind.width, kind.split)
        (from, to) = ((kind.from.x, kind.from.y, kind.from.z), (kind.to.x, kind.to.y, kind.to.z))
    }

    /// What is visible at this moment and how many pieces it has.
    static func parts(of shell: FireworkShell, at time: Double) -> [(Part, Int)] {
        let age = Float(time - shell.launch) - shell.rise
        if age < 0 { return [(.rise, 16)] }
        var parts = [(Part.stars, Int(shell.kind.stars * shell.kind.segments) * (shell.kind.split > 0 ? 4 : 1))]
        if age < 0.22 { parts.append((.flash, 1)) }
        if shell.kind.shape == .palm, age < 1.4 { parts.append((.trunk, 26)) }
        return parts
    }
}
