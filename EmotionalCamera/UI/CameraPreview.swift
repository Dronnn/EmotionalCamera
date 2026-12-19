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
struct CameraPreview: View {
    let engine: CameraEngine
    @State private var generation = 0

    var body: some View {
        Preview(engine: engine) { generation += 1 }
            .id(generation)
    }

    private struct Preview: UIViewRepresentable {
        @Environment(\.scenePhase) private var phase
        let engine: CameraEngine
        let recover: () -> Void

        func makeUIView(context: Context) -> MetalView {
            let view = MetalView()
            view.backgroundColor = .black
            view.layer.contentsGravity = .resizeAspectFill
            let layer = view.layer as! CAMetalLayer
            // UIKit owns the layer, so everything is set here on the main thread.
            layer.device = MTLCreateSystemDefaultDevice()
            layer.pixelFormat = .bgra8Unorm
            layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            layer.framebufferOnly = false
            layer.drawableSize = CGSize(width: Renderer.width, height: Renderer.heightInPixels)
            let presenter = PreviewPresenter(layer: layer, engine: engine)
            presenter.onRecover = recover
            view.presenter = presenter
            return view
        }

        func updateUIView(_ view: MetalView, context: Context) {
            view.active = phase == .active
        }

        static func dismantleUIView(_ view: MetalView, coordinator: ()) {
            view.presenter?.invalidate()
            view.presenter = nil
        }
    }

    final class MetalView: UIView {
        var presenter: PreviewPresenter?
        var active = false { didSet { updateVisibility() } }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            updateVisibility()
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            updateVisibility()
        }

        private func updateVisibility() {
            let ready = active && window != nil && !bounds.isEmpty
            presenter?.setVisible(maximum: ready ? window?.windowScene?.screen.maximumFramesPerSecond ?? 60 : 0)
        }

        override class var layerClass: AnyClass { CAMetalLayer.self }
    }
}
