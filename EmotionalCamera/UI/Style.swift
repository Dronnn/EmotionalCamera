//
//  Style.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

extension Color {
    static let ivory = Color(red: 1, green: 0.957, blue: 0.894)
    static let blush = Color(red: 0.91, green: 0.651, blue: 0.71)
    static let capture = Color(red: 1, green: 0.286, blue: 0.247)
    static let midnight = Color(red: 0.133, green: 0.125, blue: 0.224)
}

/// A round charcoal button over the video.
struct GlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 19))
            .foregroundStyle(Color.ivory)
            .frame(width: 36, height: 36)
            .background(.black.opacity(0.35), in: .circle)
            .background(.ultraThinMaterial, in: .circle)
            .overlay { Circle().strokeBorder(Color.ivory.opacity(0.35), lineWidth: 0.5) }
            .frame(width: 44, height: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
