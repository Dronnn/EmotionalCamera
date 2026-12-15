//
//  EffectStrip.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import SwiftUI
#if !LOCKED_CAPTURE
import TipKit

nonisolated struct LookTip: Tip {
    static let turnedOn = Event(id: "turnedOnEffect", donationLimit: .init(maximumCount: 2))

    var title: Text { Text("Hold an effect").foregroundStyle(Color.midnight) }
    var message: Text? { Text("Choose another look: gold, bright paper or hearts.").foregroundStyle(Color.midnight) }

    var rules: [Rule] {
        #Rule(Self.turnedOn) { $0.donations.count >= 2 }
    }
}
#endif

/// Effects in one row. Tap: a random look, tap again: off, long press: choose a look.
struct EffectStrip: View {
    let model: CameraModel
    @State private var choosing: Effect?
    @State private var showsAll = false
    private let featured = Effect.featured(on: .now)

    /// An effect that is on never hides.
    private var shown: [Effect] {
        featured + Effect.library.filter { effect in
            (showsAll || model.look(of: effect) != nil) && !featured.contains { $0.id == effect.id }
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 10) {
                    ForEach(shown) { effect in
                        tile(effect)
                    }
                }
                .padding(.leading, 20)
                .padding(.trailing, 8)
                .padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            // Always in sight: six effects are not all there is.
            moreButton.padding(.trailing, 14)
        }
        #if !LOCKED_CAPTURE
        .popoverTip(model.isRecording || choosing != nil ? nil : LookTip(), arrowEdge: .bottom)
        .tipBackground(Color.ivory)
        .onChange(of: choosing?.id) { _, id in
            if id != nil { LookTip().invalidate(reason: .actionPerformed) }
        }
        #endif
    }

    private var moreButton: some View {
        Button {
            withAnimation(.snappy) { showsAll.toggle() }
        } label: {
            Group {
                if showsAll {
                    Image(systemName: "chevron.left")
                } else {
                    Text(verbatim: "+\(Effect.library.count - shown.count)").monospacedDigit()
                }
            }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Color.ivory)
            .frame(width: 48, height: 48)
            .background(Color.ivory.opacity(0.14), in: .rect(cornerRadius: 11))
            .padding(3)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showsAll ? Text("Fewer effects") : Text("More effects"))
    }

    private func tile(_ effect: Effect) -> some View {
        let look = model.look(of: effect)
        return LookTile(sprite: effect.looks[look ?? 0].cover, isSelected: look != nil, side: 48)
            .locked(!model.isPro && !effect.isFree)
            .onTapGesture { model.toggle(effect) }
            .onLongPressGesture { choosing = effect }
            .popover(isPresented: Binding { choosing?.id == effect.id } set: { if !$0 { choosing = nil } }) {
                looks(of: effect)
            }
            .sensoryFeedback(.selection, trigger: look)
            .accessibilityElement()
            .accessibilityLabel(Text(effect.title))
            .accessibilityAddTraits(look == nil ? .isButton : [.isButton, .isSelected])
            .accessibilityAction { model.toggle(effect) }
            .accessibilityAction(named: Text("Choose a look")) { choosing = effect }
    }

    private func looks(of effect: Effect) -> some View {
        HStack(spacing: 8) {
            ForEach(effect.looks.indices, id: \.self) { index in
                Button {
                    model.choose(index, of: effect)
                    choosing = nil
                } label: {
                    LookTile(sprite: effect.looks[index].cover, isSelected: model.look(of: effect) == index, side: effect.looks.count == 4 ? 54 : 72)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("Look \(index + 1)"))
            }
        }
        .padding(16)
        .presentationCompactAdaptation(.popover)
    }
}

struct LookTile: View {
    let sprite: String
    let isSelected: Bool
    let side: CGFloat

    var body: some View {
        Image(sprite, bundle: .pictures)
            .resizable()
            .scaledToFit()
            .padding(side * 0.14)
            .frame(width: side, height: side)
            .background(LinearGradient(colors: [Color.midnight, .black], startPoint: .top, endPoint: .bottom))
            .clipShape(.rect(cornerRadius: side * 0.23))
            .padding(3)
            .overlay {
                RoundedRectangle(cornerRadius: side * 0.23 + 3)
                    .strokeBorder(isSelected ? Color.blush : .clear, lineWidth: 2)
            }
            .contentShape(.rect)
    }
}
