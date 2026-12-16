//
//  ExportSheet.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import SwiftUI

struct ExportSheet: View {
    @Bindable var export: ExportModel
    let save: () -> Void
    let share: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ZStack {
                    Text("Export settings").font(.system(size: 17, weight: .semibold))
                    HStack {
                        Spacer()
                        Button { dismiss() } label: { Text("Done").padding(.horizontal, 14) }
                            .buttonStyle(WideButtonStyle(isMain: false, height: 40))
                            .fixedSize()
                    }
                }
                TrimStrip(export: export)
                choice("Frames per second", export.frameRates, $export.settings.frameRate) { Text(verbatim: "\($0)") }
                choice("Resolution", export.resolutions, $export.settings.resolution) { Text(verbatim: $0.title) }
                choice("Quality", ExportSettings.Quality.allCases, $export.settings.quality) { quality in
                    switch quality {
                    case .small: Text("Small")
                    case .medium: Text("Medium")
                    case .high: Text("High")
                    }
                }
                VStack(alignment: .leading, spacing: 6) {
                    choice("Format", ExportSettings.Format.allCases, $export.settings.format) { Text(verbatim: $0 == .hevc ? "HEVC" : "H.264") }
                    Text("H.264 opens on older devices.").font(.system(size: 12)).foregroundStyle(Color.ivory.opacity(0.6))
                }
                Text("About \(export.settings.estimatedSize(of: export.duration), format: .byteCount(style: .file))")
                    .font(.system(size: 15, weight: .medium))
                    .frame(maxWidth: .infinity)
                HStack(spacing: 10) {
                    Button("Save", action: save).buttonStyle(WideButtonStyle(isMain: false, height: 50))
                    Button("Share", action: share).buttonStyle(WideButtonStyle(isMain: true, height: 50))
                }
                Link("Privacy Policy", destination: .privacyPolicy)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.ivory.opacity(0.6))
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 20)
            .padding(.top, 22)
            .padding(.bottom, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .foregroundStyle(Color.ivory)
        .overlay { if export.progress != nil { ExportProgress(export: export) } }
        .presentationDetents([.height(620)])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.midnight)
    }

    private func choice<Value: Hashable>(_ title: LocalizedStringResource, _ values: [Value], _ selection: Binding<Value>, label: @escaping (Value) -> Text) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(size: 14, weight: .semibold)).accessibilityHidden(true)
            HStack(spacing: 0) {
                ForEach(values, id: \.self) { value in
                    let isSelected = selection.wrappedValue == value
                    Button { selection.wrappedValue = value } label: {
                        label(value)
                            .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? Color.midnight : .ivory)
                            .frame(maxWidth: .infinity, minHeight: 34)
                            .background(isSelected ? Color.blush : .clear, in: .capsule)
                            .contentShape(.rect)
                    }
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .buttonStyle(.plain)
            .padding(3)
            .background(.white.opacity(0.08), in: .capsule)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text(title))
        }
    }
}

/// The video as a row of pictures with a handle at each end.
private struct TrimStrip: View {
    @Bindable var export: ExportModel
    @State private var pictures: [CGImage] = []
    @State private var grabbed: ClosedRange<Double>?

    private static let shortest = 0.5

    private var range: ClosedRange<Double> { export.settings.trim ?? 0...max(export.duration, Self.shortest) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Trim").font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(verbatim: "\(range.lowerBound.clock) - \(range.upperBound.clock)")
                    .font(.system(size: 13).monospacedDigit())
                    .foregroundStyle(Color.ivory.opacity(0.7))
            }
            GeometryReader { proxy in
                let scale = proxy.size.width / max(export.duration, Self.shortest)
                let left = range.lowerBound * scale, right = range.upperBound * scale
                HStack(spacing: 0) {
                    ForEach(pictures.indices, id: \.self) { index in
                        Image(decorative: pictures[index], scale: 1)
                            .resizable()
                            .scaledToFill()
                            .frame(width: proxy.size.width / CGFloat(pictures.count), height: proxy.size.height)
                            .clipped()
                    }
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .leading)
                .background(.white.opacity(0.08))
                .overlay(alignment: .leading) { Color.black.opacity(0.6).frame(width: left) }
                .overlay(alignment: .trailing) { Color.black.opacity(0.6).frame(width: max(0, proxy.size.width - right)) }
                .clipShape(.rect(cornerRadius: 6))
                .overlay(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7)
                        .strokeBorder(Color.blush, lineWidth: 4)
                        .frame(width: max(8, right - left))
                        .offset(x: left)
                        .allowsHitTesting(false)
                }
                handle("Start", at: left) { start, shift in
                    let value = min(max(0, start.lowerBound + shift / scale), start.upperBound - Self.shortest)
                    set(value...start.upperBound)
                }
                handle("End", at: right) { start, shift in
                    let value = max(min(export.duration, start.upperBound + shift / scale), start.lowerBound + Self.shortest)
                    set(start.lowerBound...value)
                }
            }
            .frame(height: 52)
        }
        .disabled(export.duration <= Self.shortest)
        .task { await loadPictures() }
    }

    private func set(_ range: ClosedRange<Double>) {
        let isWhole = range.lowerBound < 0.05 && range.upperBound > export.duration - 0.05
        export.settings.trim = isWhole ? nil : range
    }

    private func handle(_ title: LocalizedStringResource, at x: CGFloat, move: @escaping (ClosedRange<Double>, CGFloat) -> Void) -> some View {
        Capsule()
            .fill(Color.blush)
            .frame(width: 10, height: 52)
            .frame(width: 44, height: 60)
            .contentShape(.rect)
            .position(x: x, y: 26)
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .global)
                    .onChanged { drag in
                        let start = grabbed ?? range
                        grabbed = start
                        export.isTrimming = true
                        move(start, drag.translation.width)
                    }
                    .onEnded { _ in
                        grabbed = nil
                        export.isTrimming = false
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(Text(title))
            .accessibilityAdjustableAction { direction in
                move(range, direction == .increment ? 10 : -10)
            }
    }

    private func loadPictures() async {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: export.source))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 160, height: 160)
        for index in 0..<9 {
            let time = CMTime(seconds: export.duration * (Double(index) + 0.5) / 9, preferredTimescale: 600)
            if let picture = try? await generator.image(at: time).image { pictures.append(picture) }
        }
    }
}
