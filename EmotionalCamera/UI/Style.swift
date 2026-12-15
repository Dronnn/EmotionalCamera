//
//  Style.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

nonisolated extension Color {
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

/// A charcoal capsule with a title over the video.
struct CapsuleGlyphStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(Color.ivory)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(.black.opacity(0.35), in: .capsule)
            .background(.ultraThinMaterial, in: .capsule)
            .overlay { Capsule().strokeBorder(Color.ivory.opacity(0.35), lineWidth: 0.5) }
            .frame(minHeight: 44)
            .contentShape(.rect)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

extension View {
    /// The mark of something that can be tried but not recorded in the free version.
    func locked(_ isLocked: Bool) -> some View {
        overlay(alignment: .topTrailing) {
            if isLocked {
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(Color.ivory)
                    .frame(width: 18, height: 18)
                    .background(Color(white: 0.12), in: .circle)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityHint(isLocked ? Text("Paid") : Text(verbatim: ""))
    }
}

/// A large button that takes the whole width.
struct WideButtonStyle: ButtonStyle {
    let isMain: Bool
    var height: CGFloat = 54
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(isMain ? Color.midnight : .ivory)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .background(isMain ? Color.blush : Color(white: 0.2), in: .capsule)
            .contentShape(.capsule)
            .opacity(configuration.isPressed ? 0.7 : isEnabled ? 1 : 0.6)
    }
}

extension URL {
    static let privacyPolicy = URL(string: "https://github.com/Dronnn/EmotionalCamera/blob/main/PRIVACY.md")!
    static let support = URL(string: "https://github.com/Dronnn/EmotionalCamera/blob/main/SUPPORT.md")!
}
