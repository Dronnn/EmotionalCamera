//
//  CameraPreview.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Metal
import QuartzCore
import SwiftUI

/// Shows the frames that the engine renders.
struct CameraPreview: UIViewRepresentable {
    let engine: CameraEngine

    func makeUIView(context: Context) -> MetalView {
        let view = MetalView()
        view.backgroundColor = .black
        view.layer.contentsGravity = .resizeAspectFill
        nonisolated(unsafe) let layer = view.layer as! CAMetalLayer
        // UIKit owns the layer, so everything is set here on the main thread.
        layer.device = MTLCreateSystemDefaultDevice()
        layer.pixelFormat = .bgra8Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        layer.framebufferOnly = false
        layer.drawableSize = CGSize(width: Renderer.width, height: Renderer.heightInPixels)
        Task { await engine.attach(layer) }
        return view
    }

    func updateUIView(_ view: MetalView, context: Context) {}

    final class MetalView: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
    }
}
