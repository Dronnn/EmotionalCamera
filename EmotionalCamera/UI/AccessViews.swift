//
//  AccessViews.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import Pictures
import SwiftUI
import UIKit

#if !LOCKED_CAPTURE

private struct NightBackground: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.24, green: 0.19, blue: 0.3), .midnight, Color(red: 0.07, green: 0.065, blue: 0.12)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

/// Before the first saving: why the photo library is needed. The system asks after Continue.
struct PhotosAccessView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "photo.badge.plus")
                .font(.system(size: 44))
                .foregroundStyle(Color.blush)
                .accessibilityHidden(true)
            Text("Save to Photos").font(.title2.bold())
            Text("The video goes to your photo library. EmotionalCam can only add videos there and never sees your photos.")
                .foregroundStyle(Color.ivory.opacity(0.75))
                .fixedSize(horizontal: false, vertical: true)
            Button("Continue") { dismiss() }
                .buttonStyle(WideButtonStyle(isMain: true))
                .padding(.top, 10)
        }
        .foregroundStyle(Color.ivory)
        .multilineTextAlignment(.center)
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { NightBackground() }
        .presentationDetents([.medium])
        .interactiveDismissDisabled()
    }
}

/// First launch: why the camera and the microphone are needed. The system asks after Continue.
struct WelcomeView: View {
    let start: () -> Void

    @ScaledMetric(relativeTo: .largeTitle) private var titleSize = 34
    @ScaledMetric private var textSize = 17

    var body: some View {
        GeometryReader { proxy in
            ScrollView {
                content(height: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background { NightBackground() }
    }

    private func content(height: CGFloat) -> some View {
        let scale = min(1, max(0.45, (height - 456) / 330))
        return VStack(spacing: 0) {
            pictures.scaleEffect(scale).frame(height: 330 * scale)
            Spacer(minLength: 12)
            VStack(spacing: 8) {
                Text("Send a feeling").font(.system(size: titleSize, weight: .bold))
                Text("Short video messages with hearts, snow and confetti around you.")
                    .font(.system(size: textSize))
                    .foregroundStyle(Color.ivory.opacity(0.75))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 270)
            }
            VStack(spacing: 10) {
                reason("Camera", "To film you and what you see", icon: "arrow.triangle.2.circlepath.camera")
                reason("Microphone", "To record your voice with the video", icon: "mic")
            }
            .padding(.top, 30)
            PageDots(page: 3).padding(.top, 18)
            Button("Continue", action: start)
                .buttonStyle(WideButtonStyle(isMain: true))
                .padding(.top, 18)
            Text("Videos stay on your iPhone until you share them.")
                .font(.footnote)
                .foregroundStyle(Color.ivory.opacity(0.6))
                .padding(.top, 18)
            Link("Privacy Policy", destination: .privacyPolicy)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.blush)
                .frame(minHeight: 44)
                .padding(.bottom, 8)
        }
        .foregroundStyle(Color.ivory)
        .padding(.horizontal, 24)
        .multilineTextAlignment(.center)
        .frame(minHeight: height)
    }

    private var pictures: some View {
        ZStack {
            card("welcome_dog", width: 188, height: 252).rotationEffect(.degrees(-7)).offset(x: -10, y: -6)
            card("welcome_selfie", width: 100, height: 134).rotationEffect(.degrees(8)).offset(x: 72, y: 82)
            sprite("heart_glass_front", 38, x: -144, y: -118, angle: -12)
            sprite("heart_iridescent", 34, x: 146, y: -92, angle: 12)
            sprite("foil_gold", 26, x: 122, y: -134, angle: 24)
            sprite("heart_pearl", 62, x: -112, y: 112, angle: -10)
            sprite("foil_blush", 24, x: -118, y: 66, angle: 20)
            sprite("ribbon_gold", 54, x: 154, y: 98, angle: 8)
            sprite("heart_lilac", 120, x: -186, y: 20, angle: 20).blur(radius: 9)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 330)
        .accessibilityHidden(true)
    }

    private func card(_ name: String, width: CGFloat, height: CGFloat) -> some View {
        Image(name, bundle: .pictures)
            .resizable()
            .scaledToFill()
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: width * 0.13))
            .overlay { RoundedRectangle(cornerRadius: width * 0.13).strokeBorder(Color.ivory, lineWidth: 4) }
    }

    private func sprite(_ name: String, _ size: CGFloat, x: CGFloat, y: CGFloat, angle: Double) -> some View {
        Image(name, bundle: .pictures).resizable().scaledToFit().frame(width: size, height: size).rotationEffect(.degrees(angle)).offset(x: x, y: y)
    }

    private func reason(_ title: LocalizedStringResource, _ text: LocalizedStringResource, icon: String) -> some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.system(size: 19))
                .foregroundStyle(Color.blush)
                .frame(width: 44, height: 44)
                .background(Color.blush.opacity(0.2), in: .circle)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.callout.weight(.semibold))
                Text(text).font(.subheadline).foregroundStyle(Color.ivory.opacity(0.7))
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(.white.opacity(0.07), in: .rect(cornerRadius: 18))
        .accessibilityElement(children: .combine)
    }
}

struct CameraOffView: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer()
            Image(systemName: "video.slash")
                .font(.system(size: 40, weight: .light))
                .foregroundStyle(Color.blush)
                .frame(width: 120, height: 120)
                .background(Color.blush.opacity(0.18), in: .circle)
                .accessibilityHidden(true)
            Text("The camera is off").font(.system(size: 30, weight: .bold)).padding(.top, 40)
            Text("Open Settings and turn on Camera. Then come back, and we can start.")
                .font(.system(size: 17))
                .foregroundStyle(Color.ivory.opacity(0.7))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 260)
                .padding(.top, 10)
            Spacer()
            Spacer()
            Button("Open Settings", action: openSettings).buttonStyle(WideButtonStyle(isMain: true))
        }
        .foregroundStyle(Color.ivory)
        .padding(.horizontal, 24)
        .padding(.bottom, 62)
        .background { NightBackground() }
    }
}

private func openSettings() {
    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
}
#endif

/// Recording works without the microphone, so this is only a note.
struct SilentNote: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "mic.slash").font(.system(size: 19)).foregroundStyle(Color.blush).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Video will have no sound").font(.system(size: 15, weight: .semibold))
                Text("Microphone is off in Settings").font(.system(size: 13)).foregroundStyle(Color.ivory.opacity(0.7))
            }
            Spacer(minLength: 0)
            #if !LOCKED_CAPTURE
            Button("Settings", action: openSettings)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Color.midnight)
                .padding(.horizontal, 14)
                .frame(height: 34)
                .background(Color.blush, in: .capsule)
                .frame(minHeight: 44)
            #endif
        }
        .foregroundStyle(Color.ivory)
        .padding(.horizontal, 16)
        .frame(height: 64)
        .background(Color.midnight.opacity(0.9), in: .rect(cornerRadius: 20))
    }
}
