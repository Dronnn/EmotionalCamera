//
//  GestureLayer.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

/// Converts between the screen and the frame. The frame fills the screen and is cropped at the sides.
nonisolated struct FrameGeometry: Equatable {
    var size: CGSize

    /// Points in one frame width.
    var scale: CGFloat { max(size.width, size.height / CGFloat(Renderer.height)) }
    private var origin: CGPoint {
        CGPoint(x: (size.width - scale) / 2, y: (size.height - scale * CGFloat(Renderer.height)) / 2)
    }

    func frame(_ point: CGPoint) -> SIMD2<Float> {
        SIMD2(Float((point.x - origin.x) / scale), Float((point.y - origin.y) / scale))
    }

    func screen(_ point: SIMD2<Float>) -> CGPoint {
        CGPoint(x: CGFloat(point.x) * scale + origin.x, y: CGFloat(point.y) * scale + origin.y)
    }
}

/// Moves, turns and scales the touched layer. All three gestures run at the same time.
struct GestureLayer: UIViewRepresentable {
    struct Change {
        var translation: SIMD2<Float> = .zero
        var scale: Float = 1
        var rotation: Float = 0
        var anchor: SIMD2<Float>
    }

    /// Fingers are down at this point: choose the layer to move.
    let begin: (SIMD2<Float>) -> Void
    let change: (Change) -> Void
    let end: () -> Void
    let tap: (SIMD2<Float>) -> Void

    func makeUIView(context: Context) -> GestureView { GestureView() }

    func updateUIView(_ view: GestureView, context: Context) {
        view.handlers = self
    }

    final class GestureView: UIView, UIGestureRecognizerDelegate {
        var handlers: GestureLayer?
        private var running: Set<UIGestureRecognizer> = []

        override init(frame: CGRect) {
            super.init(frame: frame)
            isMultipleTouchEnabled = true
            let pan = UIPanGestureRecognizer(target: self, action: #selector(pan))
            pan.maximumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(pinch))
            let rotation = UIRotationGestureRecognizer(target: self, action: #selector(rotate))
            for recognizer in [pan, pinch, rotation] {
                recognizer.delegate = self
                addGestureRecognizer(recognizer)
            }
            addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        private var geometry: FrameGeometry { FrameGeometry(size: bounds.size) }

        func gestureRecognizer(_ first: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith second: UIGestureRecognizer) -> Bool {
            !(first is UITapGestureRecognizer) && !(second is UITapGestureRecognizer)
        }

        /// The first recognizer to start picks the layer, the last one to finish lets it go.
        private func track(_ recognizer: UIGestureRecognizer, touch: CGPoint? = nil) -> Bool {
            switch recognizer.state {
            case .began:
                if running.isEmpty { handlers?.begin(geometry.frame(touch ?? recognizer.location(in: self))) }
                running.insert(recognizer)
                return true
            case .changed:
                return true
            default:
                running.remove(recognizer)
                if running.isEmpty { handlers?.end() }
                return false
            }
        }

        @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
            let moved = recognizer.translation(in: self), location = recognizer.location(in: self)
            guard track(recognizer, touch: CGPoint(x: location.x - moved.x, y: location.y - moved.y)) else { return }
            recognizer.setTranslation(.zero, in: self)
            handlers?.change(Change(translation: SIMD2(Float(moved.x / geometry.scale), Float(moved.y / geometry.scale)), anchor: geometry.frame(location)))
        }

        @objc private func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard track(recognizer), recognizer.numberOfTouches > 1 else { return }
            handlers?.change(Change(scale: Float(recognizer.scale), anchor: geometry.frame(recognizer.location(in: self))))
            recognizer.scale = 1
        }

        @objc private func rotate(_ recognizer: UIRotationGestureRecognizer) {
            guard track(recognizer), recognizer.numberOfTouches > 1 else { return }
            handlers?.change(Change(rotation: Float(recognizer.rotation), anchor: geometry.frame(recognizer.location(in: self))))
            recognizer.rotation = 0
        }

        @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
            handlers?.tap(geometry.frame(recognizer.location(in: self)))
        }
    }
}
