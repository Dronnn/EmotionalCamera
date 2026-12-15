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
    let sprites: SpriteStore
    private let framePass = MTLRenderPassDescriptor()
    private let maskPass = MTLRenderPassDescriptor()
    private var particles: [PlacedParticle] = []
    private var batches = ParticleBatches()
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
        try apply(SpriteStore.prepare(emitters, keeping: sprites.slices, device: device))
    }

    func apply(_ update: SpriteStore.Update) throws {
        try sprites.apply(update)
        fields = update.fields
        shows = fields.compactMap { field in
            let emitter = field.emitter
            guard case let .show(kinds) = emitter.mechanic else { return nil }
            return (FireworkShow(kinds: kinds, seed: emitter.seed), emitter.depth.lowerBound)
        }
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
              bell: Placement? = nil, slot: Int = 0, into target: any MTLTexture, using commands: any MTLCommandBuffer) {
        particles.removeAll(keepingCapacity: true)
        for field in fields { field.append(at: time, tuning: tuning, bell: bell, to: &particles) }
        batches.prepare(particles, slot: slot, device: device)
        if batches.veils.isEmpty && batches.glow.isEmpty && shows.isEmpty {
            isSoftMaskFresh = true
        } else {
            updateSoftMask(with: mask, using: commands)
        }

        let pass = framePass
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        defer { pass.colorAttachments[0].texture = nil }
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        var height = Self.height
        encoder.setVertexBytes(&height, length: MemoryLayout<Float>.size, index: 1)

        func draw(_ range: Range<Int>, _ pipeline: any MTLRenderPipelineState) {
            guard !range.isEmpty, let buffer = batches.buffers[slot] else { return }
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentTexture(sprites.texture, index: 0)
            encoder.setVertexBuffer(buffer, offset: range.lowerBound * MemoryLayout<Particle>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: range.count)
        }

        encoder.setRenderPipelineState(framePipeline)
        encoder.setFragmentTexture(frame, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        if !batches.veils.isEmpty {
            setSoftMask(isActive: true, target: target, on: encoder)
            draw(batches.veils, veilPipeline)
        }
        draw(batches.far, spritePipeline)
        if let mask, !batches.far.isEmpty {
            encoder.setRenderPipelineState(subjectPipeline)
            encoder.setFragmentTexture(frame, index: 0)
            encoder.setFragmentTexture(mask, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        // Light is added after the subject: it fades out around it and has no cut edge.
        if !batches.glow.isEmpty {
            setSoftMask(isActive: true, target: target, on: encoder)
            draw(batches.glow, lightPipeline)
        }
        for (show, depth) in shows {
            setSoftMask(isActive: depth + tuning.depth * 0.55 < Emitter.subjectDepth, target: target, on: encoder)
            encoder.setRenderPipelineState(sparkPipeline)
            show.forEachShell(at: time, tuning: tuning) { self.draw($0, at: time, with: encoder) }
        }
        if let window {
            var size = SIMD2(window.placement.width, window.placement.width * SelfieWindow.aspect)
            encoder.setRenderPipelineState(windowPipeline)
            encoder.setFragmentTexture(window.picture, index: 0)
            encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
            var particle = Particle(center: window.placement.center, size: size, rotation: window.placement.rotation)
            encoder.setVertexBytes(&particle, length: MemoryLayout<Particle>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
        }
        draw(batches.near, spritePipeline)

        for layer in overlay {
            guard let texture = overlayTextures[layer.key] else { continue }
            let placement = layer.placement, aspect = Float(texture.height) / Float(texture.width)
            encoder.setRenderPipelineState(overlayPipeline)
            encoder.setFragmentTexture(texture, index: 0)
            var particle = Particle(center: placement.center, size: [placement.width, placement.width * aspect], rotation: placement.rotation)
            encoder.setVertexBytes(&particle, length: MemoryLayout<Particle>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
        }
    }

    /// - Parameter isActive: false for light in front of the subject.
    private func setSoftMask(isActive: Bool, target: any MTLTexture, on encoder: any MTLRenderCommandEncoder) {
        var size = SIMD3(Float(target.width), Float(target.height), isActive ? 1 : 0)
        encoder.setFragmentTexture(softMask, index: 1)
        encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
    }

    private func draw(_ shell: FireworkShell, at time: Double, with encoder: any MTLRenderCommandEncoder) {
        func draw(_ part: ShellUniforms.Part, _ count: Int) {
            var uniforms = ShellUniforms(shell, part: part, time: time, height: Self.height)
            encoder.setVertexBytes(&uniforms, length: MemoryLayout.size(ofValue: uniforms), index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        let age = Float(time - shell.launch) - shell.rise
        if age < 0 { return draw(.rise, 16) }
        draw(.stars, Int(shell.kind.stars * shell.kind.segments) * (shell.kind.split > 0 ? 4 : 1))
        if age < 0.22 { draw(.flash, 1) }
        if shell.kind.shape == .palm, age < 1.4 { draw(.trunk, 26) }
    }

    private func updateSoftMask(with mask: (any MTLTexture)?, using commands: any MTLCommandBuffer) {
        let pass = maskPass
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
}

/// A stable counting sort. The camera reuses a slot only after its command buffer completes.
private nonisolated struct ParticleBatches {
    private static let middle = 257, flat = 514
    private var offsets = [Int](repeating: 0, count: flat + 1)
    private(set) var buffers: [(any MTLBuffer)?] = [nil, nil, nil]

    var veils: Range<Int> { 0..<offsets[0] }
    var far: Range<Int> { offsets[0]..<offsets[Self.middle - 1] }
    var glow: Range<Int> { far.upperBound..<offsets[Self.middle] }
    var near: Range<Int> { glow.upperBound..<offsets[Self.flat] }

    private static func bucket(_ value: PlacedParticle) -> Int {
        if value.isVeil { return 0 }
        if value.isFlat { return flat }
        let depth = Int((value.depth - Emitter.subjectDepth) * 240)
        if value.depth < Emitter.subjectDepth {
            return value.isLight ? middle : max(1, middle - 1 + depth)
        }
        return min(flat - 1, middle + 1 + depth)
    }

    mutating func prepare(_ values: [PlacedParticle], slot: Int, device: any MTLDevice) {
        offsets.withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        guard !values.isEmpty else { return }
        let length = MemoryLayout<Particle>.stride * values.count
        if (buffers[slot]?.length ?? 0) < length {
            buffers[slot] = device.makeBuffer(length: max(65536, length * 2), options: .storageModeShared)
        }
        guard let buffer = buffers[slot] else { return }
        for value in values { offsets[Self.bucket(value)] += 1 }
        var start = 0
        for index in offsets.indices {
            let count = offsets[index]
            offsets[index] = start
            start += count
        }
        let particles = buffer.contents().bindMemory(to: Particle.self, capacity: values.count)
        for value in values {
            let index = Self.bucket(value)
            particles[offsets[index]] = value.particle
            offsets[index] += 1
        }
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
}
