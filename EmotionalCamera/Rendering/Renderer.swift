//
//  Renderer.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import CoreVideo
import Metal
import MetalPerformanceShaders

nonisolated enum RendererError: Error {
    case setup
    case sprite(String)
}

/// Composites the camera, effects, picture frame and movable layers.
/// Not thread-safe: it belongs to the camera engine.
nonisolated final class Renderer {
    static let width = Resolution.fullHD.width
    static let heightInPixels = Resolution.fullHD.height
    /// Frame height in frame widths.
    static let height = Float(heightInPixels) / Float(width)

    let device: any MTLDevice
    let queue: any MTLCommandQueue
    let sprites: SpriteStore
    private let framePass = MTLRenderPassDescriptor()
    private let maskPass = MTLRenderPassDescriptor()
    private var particles: [PlacedParticle] = []
    private var batches = ParticleBatches()

    /// The GPU may still read the particles of a slot that was given up.
    func forget(slot: Int) { batches.buffers[slot] = nil }
    private let framePipeline: any MTLRenderPipelineState
    private var stencil: (any MTLTexture)?
    private let markFar: any MTLDepthStencilState
    private let testFar: any MTLDepthStencilState
    private let noStencil: any MTLDepthStencilState
    private let coveragePipeline: any MTLRenderPipelineState
    private let cachedSubjectPipeline: any MTLRenderPipelineState
    private var coverage: (any MTLTexture)?
    private var hasCoverage = false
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
    private var trees: (picture: any MTLTexture, field: ParticleField)?
    private var shows: [(show: FireworkShow, depth: Float)] = []

    private var overlay: [OverlayLayer] = []
    private var overlayTextures: [OverlayLayer.Key: any MTLTexture] = [:]
    var tuning = EffectTuning()
    var border: Border?
    private var mark: (any MTLTexture)?

    struct Border {
        let look: PictureFrame.Look
        let texture: any MTLTexture
    }

    /// Far sprites need a subject mask.
    var needsSubject: Bool {
        fields.contains { field in
            let emitter = field.emitter
            return !emitter.isFlat && (emitter.isBackdrop || emitter.depth.lowerBound + tuning.depth * 0.55 < Emitter.subjectDepth)
        }
    }

    func isMoving(at time: Double, bell: Bell?) -> Bool {
        fields.contains { field in
            switch field.emitter.mechanic {
            case .prop, .icicles: false
            case .bell: time - (bell?.time ?? 0) < 12 // Damping leaves less than a pixel.
            default: true
            }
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
        func pipeline(_ vertex: String, _ fragment: String, averages: Bool = false, coverage: Bool = false) throws -> any MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: vertex)
            descriptor.fragmentFunction = library.makeFunction(name: fragment)
            if !averages && !coverage { descriptor.stencilAttachmentPixelFormat = .stencil8 }
            let color = descriptor.colorAttachments[0]!
            color.pixelFormat = coverage ? .r8Unorm : .bgra8Unorm
            color.isBlendingEnabled = !coverage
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
        func stencilState(writing: Bool) throws -> any MTLDepthStencilState {
            let face = MTLStencilDescriptor()
            face.stencilCompareFunction = writing ? .always : .equal
            face.depthStencilPassOperation = writing ? .replace : .keep
            let descriptor = MTLDepthStencilDescriptor()
            descriptor.frontFaceStencil = face
            descriptor.backFaceStencil = face
            guard let state = device.makeDepthStencilState(descriptor: descriptor) else { throw RendererError.setup }
            return state
        }
        // SimMetalHost rejects a nil depth-stencil state after the subject pass.
        guard let disabled = device.makeDepthStencilState(descriptor: MTLDepthStencilDescriptor()) else { throw RendererError.setup }
        noStencil = disabled
        markFar = try stencilState(writing: true)
        testFar = try stencilState(writing: false)
        framePipeline = try pipeline("frameVertex", "frameFragment")
        coveragePipeline = try pipeline("frameVertex", "coverageFragment", coverage: true)
        cachedSubjectPipeline = try pipeline("frameVertex", "cachedSubjectFragment")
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

    private(set) var tree: (name: String, texture: any MTLTexture)?

    func setEmitters(_ emitters: [Emitter]) throws {
        try apply(SpriteStore.prepare(emitters, keeping: sprites.slices, loadedTree: tree?.name, queue: queue))
    }

    func apply(_ update: SpriteStore.Update) throws {
        try sprites.apply(update)
        fields = update.fields
        tree = update.tree.flatMap { new in
            (new.texture ?? (tree?.name == new.name ? tree?.texture : nil)).map { (new.name, $0) }
        }
        trees = tree.flatMap { tree in
            fields.first { if case .trees = $0.emitter.mechanic { true } else { false } }.map { (tree.texture, $0) }
        }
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
            let image = layer.image
            overlayTextures[layer.key] = try? Self.makeTexture(width: image.width, height: image.height, queue: queue) { context, rect in
                context.draw(image, in: rect)
            }
        }
    }

    func setMark(_ isOn: Bool) throws {
        guard isOn != (mark != nil) else { return }
        guard isOn else {
            mark = nil
            return
        }
        guard let image = Watermark.image(for: CGFloat(Self.width)) else { throw RendererError.setup }
        mark = try Self.makeTexture(width: image.width, height: image.height, queue: queue) { $0.draw(image, in: $1) }
    }

    static func makeTexture(width: Int, height: Int, queue: any MTLCommandQueue, draw: (CGContext, CGRect) -> Void) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: true)
        descriptor.usage = .shaderRead
        guard let texture = queue.device.makeTexture(descriptor: descriptor) else { throw RendererError.setup }
        try withPixels(width: width, height: height) { context in
            draw(context, CGRect(x: 0, y: 0, width: width, height: height))
        } use: { bytes, bytesPerRow in
            texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: bytesPerRow)
        }
        if texture.mipmapLevelCount > 1 {
            guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeBlitCommandEncoder() else { throw RendererError.setup }
            encoder.generateMipmaps(for: texture)
            encoder.endEncoding()
            commands.commit()
        }
        return texture
    }

    /// The texture shares memory with the pixel buffer. Keep the returned object until the GPU is done.
    func texture(from picture: Picture) -> CVMetalTexture? {
        let buffer = picture.pixels
        var texture: CVMetalTexture?
        let format: MTLPixelFormat = CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_OneComponent8 ? .r8Unorm : .bgra8Unorm
        CVMetalTextureCacheCreateTextureFromImage(nil, textureCache, buffer, nil, format, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &texture)
        return texture
    }

    func draw(frame: any MTLTexture, mask: (any MTLTexture)?, time: Double, window: Window? = nil,
              bell: Placement? = nil, slot: Int = 0, into target: any MTLTexture, using commands: any MTLCommandBuffer,
              repeated: Bool = false, fast: Bool = false) {
        if fields.isEmpty, border == nil, overlay.isEmpty, mark == nil, window == nil,
           frame.width == target.width, frame.height == target.height, let blit = commands.makeBlitCommandEncoder() {
            blit.copy(from: frame, to: target)
            blit.endEncoding()
            return
        }
        particles.removeAll(keepingCapacity: true)
        for field in fields { field.append(at: time, tuning: tuning, bell: bell, to: &particles) }
        batches.prepare(particles, slot: slot, device: device)
        if batches.veils.isEmpty && batches.glow.isEmpty && shows.isEmpty {
            isSoftMaskFresh = true
        } else if !repeated {
            updateSoftMask(with: mask, using: commands)
        }

        // At high refresh the same picture can be sampled twice at different sprite positions.
        // Refine its matte once. At 60 Hz keep the stencil-only path, especially on A13.
        if !repeated { hasCoverage = false }
        if fast, !hasCoverage, let mask, !batches.far.isEmpty {
            cacheCoverage(frame: frame, mask: mask, using: commands)
        }

        // Keep coverage on tile memory. Only pixels touched by distant sprites need the expensive matte.
        if stencil?.width != target.width || stencil?.height != target.height {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .stencil8, width: target.width,
                                                                      height: target.height, mipmapped: false)
            descriptor.usage = .renderTarget
            #if targetEnvironment(simulator)
            descriptor.storageMode = .private
            #else
            descriptor.storageMode = .memoryless
            #endif
            stencil = device.makeTexture(descriptor: descriptor)
        }
        guard let stencil else { return }
        let pass = framePass
        pass.stencilAttachment.texture = stencil
        pass.stencilAttachment.loadAction = .clear
        pass.stencilAttachment.storeAction = .dontCare
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = border == nil ? .dontCare : .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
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

        func drawPicture(_ texture: any MTLTexture, _ particle: Particle) {
            var particle = particle
            encoder.setRenderPipelineState(overlayPipeline)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.setVertexBytes(&particle, length: MemoryLayout<Particle>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        let width = Double(target.width), heightInPixels = Double(target.height)
        if let look = border?.look {
            let scene = look.scene, window = look.window
            encoder.setViewport(MTLViewport(originX: scene.minX * width, originY: scene.minY * heightInPixels,
                                            width: scene.width * width, height: scene.height * heightInPixels, znear: 0, zfar: 1))
            let x = Int(window.minX * width), y = Int(window.minY * heightInPixels)
            encoder.setScissorRect(MTLScissorRect(x: x, y: y, width: Int((window.maxX * width).rounded(.up)) - x,
                                                  height: Int((window.maxY * heightInPixels).rounded(.up)) - y))
        }

        encoder.setRenderPipelineState(framePipeline)
        encoder.setFragmentTexture(frame, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)

        let restoreSubject = mask != nil && !batches.far.isEmpty
        if restoreSubject {
            encoder.setStencilReferenceValue(1)
            encoder.setDepthStencilState(markFar)
        }
        if !batches.veils.isEmpty {
            encoder.setFragmentTexture(softMask, index: 1)
            draw(batches.veils, veilPipeline)
        }
        func drawTrees(near: Bool) {
            guard let trees, near == (trees.field.emitter.depth.lowerBound + tuning.depth * 0.55 >= Emitter.subjectDepth) else { return }
            let width = Float(trees.picture.width) / Float(trees.picture.height)
            for tree in trees.field.trees(tuning: tuning) {
                drawPicture(trees.picture, Particle(center: [tree.x, Self.height - tree.height / 2], size: [tree.height * width, tree.height]))
            }
        }
        drawTrees(near: false)
        draw(batches.far, spritePipeline)
        if restoreSubject, let mask {
            encoder.setDepthStencilState(testFar)
            encoder.setRenderPipelineState(hasCoverage ? cachedSubjectPipeline : subjectPipeline)
            encoder.setFragmentTexture(frame, index: 0)
            encoder.setFragmentTexture(hasCoverage ? coverage : mask, index: 1)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            encoder.setDepthStencilState(noStencil)
        }
        // Light is added after the subject: it fades out around it and has no cut edge.
        if !batches.glow.isEmpty {
            encoder.setFragmentTexture(softMask, index: 1)
            draw(batches.glow, lightPipeline)
        }
        for (show, depth) in shows {
            var behind: Float = depth + tuning.depth * 0.55 < Emitter.subjectDepth ? 1 : 0
            encoder.setFragmentTexture(softMask, index: 1)
            encoder.setFragmentBytes(&behind, length: MemoryLayout<Float>.size, index: 0)
            encoder.setRenderPipelineState(sparkPipeline)
            show.forEachShell(at: time, tuning: tuning) { self.draw($0, at: time, with: encoder) }
        }
        func drawWindow(_ window: Window) {
            var size = SIMD2(window.placement.width, window.placement.width * SelfieWindow.aspect)
            encoder.setRenderPipelineState(windowPipeline)
            encoder.setFragmentTexture(window.picture, index: 0)
            encoder.setFragmentBytes(&size, length: MemoryLayout.size(ofValue: size), index: 0)
            var particle = Particle(center: window.placement.center, size: size, rotation: window.placement.rotation)
            encoder.setVertexBytes(&particle, length: MemoryLayout<Particle>.stride, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: 1)
        }
        if border == nil, let window { drawWindow(window) }
        drawTrees(near: true)
        draw(batches.near, spritePipeline)

        if let border {
            encoder.setViewport(MTLViewport(originX: 0, originY: 0, width: width, height: heightInPixels, znear: 0, zfar: 1))
            encoder.setScissorRect(MTLScissorRect(x: 0, y: 0, width: target.width, height: target.height))
            drawPicture(border.texture, Particle(center: [0.5, height / 2], size: [1, height]))
            if let window { drawWindow(window) }
        }

        for layer in overlay {
            guard let texture = overlayTextures[layer.key] else { continue }
            let placement = layer.placement, aspect = Float(texture.height) / Float(texture.width)
            drawPicture(texture, Particle(center: placement.center, size: [placement.width, placement.width * aspect], rotation: placement.rotation))
        }

        // Over everything, on whole pixels to stay sharp.
        if let mark {
            let origin = Watermark.origin(in: border?.look.window, height: CGFloat(mark.height) / CGFloat(Self.heightInPixels))
            let corner = SIMD2(Float(origin.x) * Float(Self.width), Float(origin.y) * Float(Self.heightInPixels)).rounded(.down)
            let size = SIMD2(Float(mark.width), Float(mark.height))
            drawPicture(mark, Particle(center: (corner + size / 2) / Float(Self.width), size: size / Float(Self.width)))
        }
    }

    func smallCopy(of picture: any MTLTexture, using commands: any MTLCommandBuffer) -> (any MTLTexture)? {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: 270, height: 480, mipmapped: false)
        descriptor.usage = [.shaderRead, .shaderWrite]
        descriptor.storageMode = .shared
        guard let copy = device.makeTexture(descriptor: descriptor) else { return nil }
        MPSImageBilinearScale(device: device).encode(commandBuffer: commands, sourceTexture: picture, destinationTexture: copy)
        return copy
    }

    static func image(of texture: any MTLTexture) -> CGImage? {
        let info = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: texture.width, height: texture.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info),
              let data = context.data
        else { return nil }
        texture.getBytes(data, bytesPerRow: context.bytesPerRow, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return context.makeImage()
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

    private func cacheCoverage(frame: any MTLTexture, mask: any MTLTexture, using commands: any MTLCommandBuffer) {
        if coverage == nil {
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Self.width,
                                                                      height: Self.heightInPixels, mipmapped: false)
            descriptor.usage = [.renderTarget, .shaderRead]
            descriptor.storageMode = .private
            coverage = device.makeTexture(descriptor: descriptor)
        }
        guard let coverage else { return }
        maskPass.colorAttachments[0].texture = coverage
        maskPass.colorAttachments[0].loadAction = .dontCare
        maskPass.colorAttachments[0].storeAction = .store
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: maskPass) else { return }
        encoder.setRenderPipelineState(coveragePipeline)
        encoder.setFragmentTexture(frame, index: 0)
        encoder.setFragmentTexture(mask, index: 1)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        encoder.endEncoding()
        hasCoverage = true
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
    var buffers: [(any MTLBuffer)?] = Array(repeating: nil, count: 6)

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
