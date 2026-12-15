//
//  LayerFrames.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

/// The selection around a sticker or caption, and places of all layers for VoiceOver. Never part of the video.
struct LayerFrames: View {
    let model: CameraModel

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
            ForEach(model.items) { item in
                frame(item.placement, aspect: item.aspect, in: geometry)
                    .accessibilityElement()
                    .accessibilityLabel(label(of: item))
                    .accessibilityIdentifier("layer")
                    .allowsHitTesting(false)
            }
            if let item = model.selectedItem, !model.isRecording {
                selection(item, in: geometry)
            }
        }
        .ignoresSafeArea()
    }

    private func frame(_ placement: Placement, aspect: Float, in geometry: FrameGeometry) -> some View {
        let width = CGFloat(placement.width) * geometry.scale
        return Color.clear
            .frame(width: width, height: width * CGFloat(aspect))
            .rotationEffect(.radians(Double(placement.rotation)))
            .position(geometry.screen(placement.center))
    }

    private func selection(_ item: OverlayItem, in geometry: FrameGeometry) -> some View {
        let width = CGFloat(item.placement.width) * geometry.scale + 12, height = width * CGFloat(item.aspect)
        return RoundedRectangle(cornerRadius: 8)
            .strokeBorder(Color.ivory.opacity(0.8), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            .allowsHitTesting(false)
            .overlay(alignment: .topTrailing) {
                Button("Remove", systemImage: "xmark") { model.removeSelected() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(GlyphButtonStyle())
                    .offset(x: 22, y: -22)
            }
            .frame(width: width, height: height)
            .rotationEffect(.radians(Double(item.placement.rotation)))
            .position(geometry.screen(item.placement.center))
    }

    private func label(of item: OverlayItem) -> Text {
        switch item.content {
        case let .sticker(id, _): Text(Sticker.library.first { $0.id == id }?.title ?? "Sticker")
        case let .text(caption): Text(caption.text)
        }
    }
}
