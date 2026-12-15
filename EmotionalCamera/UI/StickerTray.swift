//
//  StickerTray.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

/// All stickers. Tap: a random look, tap again: off, long press: choose a look, which also adds another copy.
struct StickerTray: View {
    let model: CameraModel
    @State private var choosing: Sticker?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 12) {
            ZStack {
                Text("Stickers").font(.system(size: 17, weight: .semibold)).accessibilityAddTraits(.isHeader)
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }
                        .buttonStyle(WideButtonStyle(isMain: false, height: 40))
                        .frame(width: 70)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 22)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 10) {
                    ForEach(Sticker.library) { sticker in
                        tile(sticker)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
        }
        .foregroundStyle(Color.ivory)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.midnight)
    }

    private func tile(_ sticker: Sticker) -> some View {
        let look = model.look(of: sticker)
        return StickerTile(sprite: sticker.looks[look ?? 0], isSelected: look != nil)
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
        Image(sprite)
            .resizable()
            .scaledToFit()
            .padding(4)
            .aspectRatio(1, contentMode: .fit)
            .background(isSelected ? Color.blush.opacity(0.25) : .clear, in: .rect(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(isSelected ? Color.blush : .clear, lineWidth: 2) }
            .contentShape(.rect)
    }
}
