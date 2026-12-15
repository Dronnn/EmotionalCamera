//
//  CameraPreview.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

/// Shows the frames that the engine renders.
struct CameraPreview: UIViewRepresentable {
    let engine: CameraEngine

    func makeUIView(context: Context) -> MetalView {
        let view = MetalView()
        view.backgroundColor = .black
        view.layer.contentsGravity = .resizeAspectFill
        nonisolated(unsafe) let layer = view.layer as! CAMetalLayer
        Task { await engine.attach(layer) }
        return view
    }

    func updateUIView(_ view: MetalView, context: Context) {}

    final class MetalView: UIView {
        override class var layerClass: AnyClass { CAMetalLayer.self }
    }
}
