//
//  CaptionEditor.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

struct CaptionEditor: View {
    @State var caption: Caption
    let isPro: Bool
    let done: (Caption) -> Void

    var body: some View {
        VStack(spacing: 18) {
            HStack {
                Spacer()
                Button { done(caption) } label: {
                    Text("Done")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(Color.ivory)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(.rect)
                }
            }
            // In line with the buttons of the camera.
            .padding(.top, 11)
            Spacer()
            CaptionField(caption: $caption)
                .accessibilityLabel(Text("Your text"))
                .overlay {
                    if caption.text.isEmpty {
                        Text("Your text").font(Font(caption.font.uiFont(size: 42))).foregroundStyle(Color.ivory.opacity(0.35)).allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                // A long text takes the free room and scrolls, the buttons stay where they are.
                .layoutPriority(1)
            Spacer()
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(CaptionFont.library) { font in
                        Button { caption.font = font } label: {
                            HStack(spacing: 6) {
                                Text(font.title).font(Font(font.uiFont(size: 19)))
                                if !isPro, !font.isFree { Image(systemName: "lock.fill").font(.system(size: 10)).opacity(0.7) }
                            }
                                .padding(.horizontal, 14)
                                .frame(height: 44)
                                .background(.white.opacity(caption.font == font ? 0.25 : 0.08), in: .capsule)
                        }
                        .foregroundStyle(Color.ivory)
                        .accessibilityAddTraits(caption.font == font ? .isSelected : [])
                        .accessibilityHint(isPro || font.isFree ? Text(verbatim: "") : Text("Paid"))
                    }
                }
            }
            .scrollIndicators(.hidden)
            Slider(value: $caption.weight) {
                Text("Weight")
            } minimumValueLabel: {
                Text(verbatim: "A").font(.system(size: 20, weight: .light))
            } maximumValueLabel: {
                Text(verbatim: "A").font(.system(size: 24, weight: .heavy))
            }
            .tint(.blush)
            .foregroundStyle(Color.ivory)
            .padding(.horizontal, 10)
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
                    .accessibilityLabel(Text(color.title))
                    .accessibilityAddTraits(caption.color == color ? .isSelected : [])
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 10)
        .background(.black.opacity(0.6))
    }
}

/// The text as it will look in the video, with its weight and shadow.
private struct CaptionField: UIViewRepresentable {
    @Binding var caption: Caption

    func makeUIView(context: Context) -> UITextView {
        let view = TextView()
        view.backgroundColor = .clear
        view.tintColor = UIColor(Color.blush)
        view.autocorrectionType = .no
        view.delegate = context.coordinator
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        DispatchQueue.main.async { view.becomeFirstResponder() }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.caption = $caption
        // Letters that are still being composed must not be replaced.
        guard view.markedTextRange == nil else { return }
        let attributes = caption.attributes(size: 42), selection = view.selectedRange
        view.attributedText = NSAttributedString(string: caption.text, attributes: attributes)
        view.typingAttributes = attributes
        view.selectedRange = selection
        view.textAlignment = .center
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? 320
        let height = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        return CGSize(width: width, height: min(height, proposal.height ?? height))
    }

    func makeCoordinator() -> Coordinator { Coordinator(caption: $caption) }

    /// Curls and shadows may reach beyond the edges until the text is so long that it scrolls.
    private final class TextView: UITextView {
        override func layoutSubviews() {
            super.layoutSubviews()
            let scrolls = contentSize.height > bounds.height + 1
            if clipsToBounds != scrolls { clipsToBounds = scrolls }
            if !scrolls, contentOffset != .zero { contentOffset = .zero }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var caption: Binding<Caption>
        init(caption: Binding<Caption>) { self.caption = caption }
        func textViewDidChange(_ view: UITextView) { caption.wrappedValue.text = view.text }
    }
}
