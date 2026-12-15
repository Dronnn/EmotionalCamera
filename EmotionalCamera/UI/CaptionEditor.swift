//
//  CaptionEditor.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

struct CaptionEditor: View {
    @State var caption: Caption
    let done: (Caption) -> Void
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button("Done") { done(caption) }
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(Color.ivory)
                    .frame(minHeight: 44)
            }
            Spacer()
            TextField("Your text", text: $caption.text, axis: .vertical)
                .font(Font(caption.font.uiFont(size: 42)))
                .foregroundStyle(Color(uiColor: caption.color.uiColor))
                .multilineTextAlignment(.center)
                .focused($isTyping)
            Spacer()
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(CaptionFont.library) { font in
                        Button { caption.font = font } label: {
                            Text(font.title)
                                .font(Font(font.uiFont(size: 19)))
                                .padding(.horizontal, 14)
                                .frame(height: 44)
                                .background(.white.opacity(caption.font == font ? 0.25 : 0.08), in: .capsule)
                        }
                        .foregroundStyle(Color.ivory)
                        .accessibilityAddTraits(caption.font == font ? .isSelected : [])
                    }
                }
            }
            .scrollIndicators(.hidden)
            HStack(spacing: 0) {
                ForEach(CaptionColor.library) { color in
                    Button { caption.color = color } label: {
                        Circle()
                            .fill(Color(uiColor: color.uiColor))
                            .strokeBorder(.white, lineWidth: caption.color == color ? 3 : 1)
                            .frame(width: 28, height: 28)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .contentShape(.rect)
                    }
                    .accessibilityLabel(Text(color.id))
                    .accessibilityAddTraits(caption.color == color ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(.black.opacity(0.6))
        .onAppear { isTyping = true }
    }
}
