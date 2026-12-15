//
//  LayerFrames.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import SwiftUI

/// The selection around a sticker or caption, and places of all layers for VoiceOver. Never part of the video.
struct LayerFrames: View {
    let model: CameraModel
    @State private var lastTouch: CGPoint?
    private static let space = "frame"

    var body: some View {
        GeometryReader { proxy in
            let geometry = FrameGeometry(size: proxy.size)
            if model.isWindowOn {
                frame(model.window, aspect: SelfieWindow.aspect, in: geometry)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Second camera"))
                    .accessibilityIdentifier("selfieWindow")
                    .allowsHitTesting(false)
            }
            if let bell = model.bell {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: model.isRecording || !model.isBellSelected)) { _ in
                    let placement = model.bellPlacement(bell.position(at: CameraModel.now))
                    ZStack {
                        frame(placement, aspect: 1, in: geometry)
                            .accessibilityElement()
                            .accessibilityLabel(Text("Ring bell"))
                            .accessibilityIdentifier("bell")
                            .accessibilityAction { model.ringBell() }
                            .allowsHitTesting(false)
                        if model.isBellSelected, !model.isRecording {
                            selection(placement, aspect: 1, in: geometry)
                        }
                    }
                }
            }
            ForEach(model.items) { item in
                frame(item.placement, aspect: item.aspect, in: geometry)
                    .accessibilityElement()
                    .accessibilityLabel(label(of: item))
                    .accessibilityIdentifier("layer")
                    .allowsHitTesting(false)
            }
            if let item = model.selectedItem, !model.isRecording {
                selection(item.placement, aspect: item.aspect, in: geometry)
            }
        }
        .coordinateSpace(.named(Self.space))
    }

    private func frame(_ placement: Placement, aspect: Float, in geometry: FrameGeometry) -> some View {
        let width = CGFloat(placement.width) * geometry.scale
        return Color.clear
            .frame(width: width, height: width * CGFloat(aspect))
            .rotationEffect(.radians(Double(placement.rotation)))
            .position(geometry.screen(placement.center))
    }

    private func selection(_ placement: Placement, aspect: Float, in geometry: FrameGeometry) -> some View {
        let width = max(44, CGFloat(placement.width) * geometry.scale + 8), height = max(40, CGFloat(placement.width * aspect) * geometry.scale + 8)
        return RoundedRectangle(cornerRadius: 12)
            .strokeBorder(Color.ivory.opacity(0.95), lineWidth: 1.5)
            .shadow(color: .black.opacity(0.35), radius: 2)
            .allowsHitTesting(false)
            .overlay(alignment: .topLeading) {
                Button("Remove", systemImage: "xmark") { model.removeSelected() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(HandleStyle())
                    .offset(x: -22, y: -22)
            }
            .overlay(alignment: .bottomTrailing) {
                HandleStyle.handle(Image(systemName: "arrow.triangle.2.circlepath"))
                    .gesture(turning(center: geometry.screen(placement.center)))
                    .offset(x: 22, y: 22)
                    .accessibilityElement()
                    .accessibilityLabel(Text("Turn and resize"))
                    .accessibilityIdentifier("turnHandle")
            }
            .frame(width: width, height: height)
            .rotationEffect(.radians(Double(placement.rotation)))
            .position(geometry.screen(placement.center))
    }

    /// The handle follows the finger around the centre of the item.
    private func turning(center: CGPoint) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named(Self.space))
            .onChanged { drag in
                let from = lastTouch ?? drag.startLocation, to = drag.location
                lastTouch = to
                let old = CGVector(dx: from.x - center.x, dy: from.y - center.y), new = CGVector(dx: to.x - center.x, dy: to.y - center.y)
                let before = hypot(old.dx, old.dy), after = hypot(new.dx, new.dy)
                guard before > 8, after > 8 else { return }
                var angle = atan2(new.dy, new.dx) - atan2(old.dy, old.dx)
                if angle > .pi { angle -= 2 * .pi } else if angle < -.pi { angle += 2 * .pi }
                model.turnSelected(scaledBy: Float(after / before), rotatedBy: Float(angle))
            }
            .onEnded { _ in lastTouch = nil }
    }

    private func label(of item: OverlayItem) -> Text {
        switch item.content {
        case let .sticker(id, _): Text(Sticker.library.first { $0.id == id }?.title ?? "Sticker")
        case let .text(caption): Text(caption.text)
        }
    }
}

/// A small round handle on the selection with a large touch area.
private struct HandleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Self.handle(configuration.label).opacity(configuration.isPressed ? 0.6 : 1)
    }

    static func handle(_ label: some View) -> some View {
        label
            .font(.system(size: 13, weight: .bold))
            .foregroundStyle(Color.midnight)
            .frame(width: 28, height: 28)
            .background(Color.ivory, in: .circle)
            .shadow(color: .black.opacity(0.3), radius: 2)
            .frame(width: 44, height: 44)
            .contentShape(.circle)
    }
}
