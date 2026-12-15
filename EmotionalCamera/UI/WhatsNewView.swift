//
//  WhatsNewView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import SwiftUI

struct WhatsNewView: View {
    let launch: Launch
    let choose: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric private var titleSize = 18
    @ScaledMetric private var textSize = 15

    var body: some View {
        VStack(spacing: 16) {
            ScrollView {
                VStack(spacing: 12) {
                    Text("What’s new").font(.largeTitle.bold())
                    Text("Version \(launch.version)").foregroundStyle(Color.ivory.opacity(0.7))
                    ForEach(launch.news) { card in
                        Button {
                            dismiss()
                            choose(card.id)
                        } label: {
                            row(card)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(card.title))
                        .accessibilityHint(Text(card.text))
                    }
                    Text("Tap a card to try it").font(.footnote).foregroundStyle(Color.ivory.opacity(0.7))
                }
                .padding(.top, 30)
            }
            Button("Continue") { dismiss() }
                .buttonStyle(WideButtonStyle(isMain: true))
        }
        .foregroundStyle(Color.ivory)
        .padding(.horizontal, 20)
        .padding(.bottom, 18)
        .presentationBackground(Color.midnight)
    }

    private func row(_ card: NewsCard) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 14))
        return layout {
            Image(card.picture, bundle: .pictures).resizable().scaledToFit().frame(width: 92, height: 92).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(card.title).font(.system(size: titleSize, weight: .semibold))
                Text(card.text).font(.system(size: textSize)).foregroundStyle(Color.ivory.opacity(0.78))
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 22))
    }
}
