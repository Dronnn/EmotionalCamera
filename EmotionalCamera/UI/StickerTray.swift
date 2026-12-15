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
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 78), spacing: 12)], spacing: 12) {
                    ForEach(Sticker.library) { sticker in
                        tile(sticker)
                    }
                }
                .padding(16)
            }
            .navigationTitle("Stickers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") { dismiss() }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func tile(_ sticker: Sticker) -> some View {
        let look = model.look(of: sticker)
        return LookTile(sprite: sticker.looks[look ?? 0], isSelected: look != nil, side: 72)
            .onTapGesture { model.toggle(sticker) }
            .onLongPressGesture { choosing = sticker }
            .popover(isPresented: Binding { choosing?.id == sticker.id } set: { if !$0 { choosing = nil } }) {
                HStack(spacing: 12) {
                    ForEach(sticker.looks.indices, id: \.self) { index in
                        Button {
                            model.add(sticker, look: index)
                            choosing = nil
                        } label: {
                            LookTile(sprite: sticker.looks[index], isSelected: false, side: 72)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text("Look \(index + 1)"))
                    }
                }
                .padding(16)
                .presentationCompactAdaptation(.popover)
            }
            .accessibilityElement()
            .accessibilityLabel(Text(sticker.title))
            .accessibilityAddTraits(look == nil ? .isButton : [.isButton, .isSelected])
            .accessibilityAction { model.toggle(sticker) }
            .accessibilityAction(named: Text("Choose a look")) { choosing = sticker }
    }
}
