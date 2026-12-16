//
//  StickerTray.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import SwiftUI

/// A picture has one frame and any number of stickers.
struct StickerTray: View {
    let model: CameraModel
    @State private var showsFrames = false
    @State private var choosing: Sticker?
    @State private var choosingFrame: PictureFrame?
    @Environment(\.dismiss) private var dismiss

    init(model: CameraModel, showsFrames: Bool = false) {
        self.model = model
        _showsFrames = State(initialValue: showsFrames)
    }

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                HStack(spacing: 0) {
                    segment("Stickers", frames: false)
                    segment("Frames", frames: true)
                }
                .padding(3)
                .background(Color.ivory.opacity(0.12), in: .capsule)
                Spacer()
                Button { dismiss() } label: { Text("Done").padding(.horizontal, 14) }
                    .buttonStyle(WideButtonStyle(isMain: false, height: 40))
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.top, 22)
            Text("Hold a picture to choose another look")
                .font(.system(size: 13))
                .foregroundStyle(Color.ivory.opacity(0.7))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 10) {
                    if showsFrames {
                        ForEach(PictureFrame.library) { frame in tile(frame) }
                    } else {
                        ForEach(Sticker.library) { sticker in tile(sticker) }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .id(showsFrames)
        }
        .foregroundStyle(Color.ivory)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.midnight)
    }

    private func segment(_ title: LocalizedStringResource, frames: Bool) -> some View {
        let selected = showsFrames == frames
        return Button {
            showsFrames = frames
        } label: {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(selected ? Color.midnight : .ivory)
                .padding(.horizontal, 12)
                .frame(minWidth: 88, minHeight: 34)
                .background(selected ? Color.blush : .clear, in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func tile(_ frame: PictureFrame) -> some View {
        let look = model.look(of: frame)
        return FrameTile(look: frame.looks[look ?? 0], isSelected: look != nil)
            .locked(!model.isPro && !frame.isFree)
            .onTapGesture { model.toggle(frame) }
            .onLongPressGesture { choosingFrame = frame }
            .popover(isPresented: Binding { choosingFrame?.id == frame.id } set: { if !$0 { choosingFrame = nil } }) {
                HStack(spacing: 8) {
                    ForEach(frame.looks.indices, id: \.self) { index in
                        Button {
                            model.choose(index, of: frame)
                            choosingFrame = nil
                        } label: {
                            FrameTile(look: frame.looks[index], isSelected: look == index).frame(width: 72)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Look \(index + 1)"))
                    }
                }
                .padding(16)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(Color.midnight)
            }
            .sensoryFeedback(.selection, trigger: look)
            .accessibilityElement()
            .accessibilityLabel(Text(frame.title))
            .accessibilityValue(look.map { Text("Look \($0 + 1)") } ?? Text("Off"))
            .accessibilityAddTraits(look == nil ? .isButton : [.isButton, .isSelected])
            .accessibilityAction { model.toggle(frame) }
            .accessibilityAction(named: Text("Choose a look")) { choosingFrame = frame }
    }

    private func tile(_ sticker: Sticker) -> some View {
        let look = model.look(of: sticker)
        return StickerTile(sprite: sticker.looks[look ?? 0], isSelected: look != nil)
            .locked(!model.isPro && !sticker.isFree)
            .onTapGesture { model.toggle(sticker) }
            .onLongPressGesture { if sticker.looks.count > 1 { choosing = sticker } }
            .popover(isPresented: Binding { choosing?.id == sticker.id } set: { if !$0 { choosing = nil } }) {
                HStack(spacing: 12) {
                    ForEach(sticker.looks.indices, id: \.self) { index in
                        Button {
                            model.add(sticker, look: index)
                            choosing = nil
                        } label: {
                            StickerTile(sprite: sticker.looks[index], isSelected: false).frame(width: 84)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Look \(index + 1)"))
                    }
                }
                .padding(16)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(Color.midnight)
            }
            .accessibilityElement()
            .accessibilityLabel(Text(sticker.title))
            .accessibilityAddTraits(look == nil ? .isButton : [.isButton, .isSelected])
            .accessibilityAction { model.toggle(sticker) }
            .accessibilityAction(named: Text("Choose a look")) { choosing = sticker }
    }
}

private struct StickerTile: View {
    let sprite: String
    let isSelected: Bool

    var body: some View {
        PictureView(sprite)
            .padding(4)
            .aspectRatio(1, contentMode: .fit)
            .background(isSelected ? Color.blush.opacity(0.25) : .clear, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(isSelected ? Color.blush : .clear, lineWidth: 2) }
            .contentShape(.rect)
    }
}

private struct FrameTile: View {
    let look: PictureFrame.Look
    let isSelected: Bool

    var body: some View {
        Color.black
            .aspectRatio(9.0 / 16, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let width = proxy.size.width, height = proxy.size.height
                    Image("welcome_selfie", bundle: .pictures)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width * look.window.width, height: height * look.window.height)
                        .clipped()
                        .position(x: width * look.window.midX, y: height * look.window.midY)
                    PictureView(look.thumbnail, side: 160).frame(width: width, height: height)
                }
            }
            .padding(3)
            .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(isSelected ? Color.blush : .clear, lineWidth: 2) }
            .contentShape(.rect)
    }
}
