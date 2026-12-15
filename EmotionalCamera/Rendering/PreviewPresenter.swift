//
//  PreviewPresenter.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreVideo
import Metal
import MetalPerformanceShaders
import QuartzCore

/// Shows recorded frames on its own queue. Waiting for the screen never delays the camera or the file:
/// while a frame is on its way, newer ones are skipped on the screen only.
nonisolated final class PreviewPresenter: @unchecked Sendable {
    private let layer: CAMetalLayer
    private let commands: any MTLCommandQueue
    private let scale: MPSImageBilinearScale
    private let cache: CVMetalTextureCache
    private let queue = DispatchQueue(label: "camera.preview", qos: .userInteractive)
    private let isFree = DispatchSemaphore(value: 1)
    private var ready: (any CAMetalDrawable)?

    init?(layer: CAMetalLayer, device: any MTLDevice) {
        var cache: CVMetalTextureCache?
        CVMetalTextureCacheCreate(nil, nil, device, nil, &cache)
        guard let cache, let commands = device.makeCommandQueue() else { return nil }
        scale = MPSImageBilinearScale(device: device)
        self.layer = layer
        self.cache = cache
        self.commands = commands
    }

    /// Fetch the next drawable while the camera renders the current one.
    func takeDrawable() -> (any CAMetalDrawable)? {
        guard isFree.wait(timeout: .now()) == .success else { return nil }
        let drawable = ready
        ready = nil
        queue.async { [self] in
            ready = layer.nextDrawable()
            isFree.signal()
        }
        return drawable
    }

    func show(_ frame: CVReadOnlyPixelBuffer) {
        guard isFree.wait(timeout: .now()) == .success else { return }
        queue.async { [self] in
            let drawable = ready ?? layer.nextDrawable()
            ready = nil
            var texture: CVMetalTexture?
            frame.withUnsafeBuffer { buffer in
                _ = CVMetalTextureCacheCreateTextureFromImage(nil, cache, buffer, nil, .bgra8Unorm, CVPixelBufferGetWidth(buffer), CVPixelBufferGetHeight(buffer), 0, &texture)
            }
            guard let texture, let source = CVMetalTextureGetTexture(texture), let drawable,
                  let buffer = commands.makeCommandBuffer()
            else {
                isFree.signal()
                return
            }
            if source.width == drawable.texture.width {
                guard let blit = buffer.makeBlitCommandEncoder() else {
                    isFree.signal()
                    return
                }
                blit.copy(from: source, to: drawable.texture)
                blit.endEncoding()
            } else {
                scale.encode(commandBuffer: buffer, sourceTexture: source, destinationTexture: drawable.texture)
            }
            buffer.present(drawable)
            nonisolated(unsafe) let kept = texture
            buffer.addCompletedHandler { [self] _ in
                withExtendedLifetime((frame, kept)) { _ = isFree.signal() }
            }
            buffer.commit()
        }
    }
}
