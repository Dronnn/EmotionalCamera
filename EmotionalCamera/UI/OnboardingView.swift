//
//  OnboardingView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import Foundation
import Pictures
import SwiftUI

struct OnboardingView: View {
    let start: () -> Void
    @State private var page = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ScaledMetric(relativeTo: .title) private var titleSize = 28
    @ScaledMetric private var textSize = 17

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let height = proxy.size.height + insets.top + insets.bottom
            TabView(selection: $page) {
                introduction(0, "Effects all around you", "Snow, hearts and fireworks fly behind you and in front of you. With sound.", height, insets)
                introduction(1, "Tap to turn on, hold to choose", "Turn on several effects at once. Every effect has more than one look.", height, insets)
                introduction(2, "Make it yours", "Add stickers and text, show yourself in a small window. Move and turn everything with your fingers.", height, insets)
                WelcomeView(start: start)
                    .padding(.top, insets.top)
                    .padding(.bottom, insets.bottom)
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(Color.midnight)
            .overlay(alignment: .topTrailing) {
                if page < 3 {
                    Button("Skip") { go(to: 3) }
                        .buttonStyle(CapsuleGlyphStyle())
                        .padding(.trailing, 18)
                        .padding(.top, insets.top + 6)
                }
            }
            .ignoresSafeArea()
        }
    }

    private func go(to index: Int) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) { page = index }
    }

    private func introduction(_ index: Int, _ title: LocalizedStringResource, _ text: LocalizedStringResource,
                              _ height: CGFloat, _ insets: EdgeInsets) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                picture(index)
                    .frame(height: min(600, max(300, height - 274)))
                VStack(spacing: 10) {
                    Text(title).font(.system(size: titleSize, weight: .bold))
                    Text(text)
                        .font(.system(size: textSize))
                        .foregroundStyle(Color.ivory.opacity(0.78))
                        .frame(maxWidth: 320)
                }
                .foregroundStyle(Color.ivory)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
                .padding(.top, -20)
                Spacer(minLength: 18)
                PageDots(page: index)
                Button("Next") { go(to: index + 1) }
                    .buttonStyle(WideButtonStyle(isMain: true))
                    .padding(.horizontal, 24)
                    .padding(.top, 22)
                    .padding(.bottom, insets.bottom + 16)
            }
            .frame(minHeight: height)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
        .tag(index)
    }

    private func picture(_ index: Int) -> some View {
        GeometryReader { proxy in
            let size = proxy.size
            Image(index == 2 ? "welcome_dog" : "welcome_selfie", bundle: .pictures)
                .resizable()
                .scaledToFill()
                .frame(width: size.width, height: size.height)
                .overlay {
                    switch index {
                    case 0: FallingSprites(moving: page == 0 && !reduceMotion)
                    case 1:
                        looks.scaleEffect(min(1, size.width / 330, size.height / 570))
                            .offset(y: size.height * 0.21)
                    default:
                        decorations.scaleEffect(min(size.width / 402, size.height / 600))
                    }
                }
                .overlay(alignment: .bottom) {
                    LinearGradient(colors: [.clear, .midnight], startPoint: .top, endPoint: .bottom)
                        .frame(height: 110)
                }
                .clipped()
        }
        .accessibilityHidden(true)
    }

    private var looks: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                LookTile(sprite: "flake_fern", isSelected: true, side: 72)
                LookTile(sprite: "snow_clump", isSelected: false, side: 72)
                LookTile(sprite: "paper_flake_2", isSelected: false, side: 72)
            }
            .frame(width: 298, height: 112)
            .background(Color.midnight.opacity(0.94), in: .rect(cornerRadius: 26))
            LookTile(sprite: "flake_fern", isSelected: true, side: 54)
                .overlay {
                    Image(systemName: "hand.tap.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(Color.ivory)
                        .shadow(radius: 4)
                        .offset(x: 24, y: 28)
                }
        }
    }

    private var decorations: some View {
        ZStack {
            Image("welcome_selfie", bundle: .pictures).resizable().scaledToFill()
                .frame(width: 104, height: 140)
                .clipShape(.rect(cornerRadius: 16))
                .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.ivory, lineWidth: 4) }
                .rotationEffect(.degrees(-9))
                .offset(x: -109, y: -126)
            Image("sticker_red_heart_1", bundle: .pictures).resizable().scaledToFit().frame(width: 78).rotationEffect(.degrees(12)).offset(x: 131, y: -87)
            Image("sticker_gold_star_1", bundle: .pictures).resizable().scaledToFit().frame(width: 64).offset(x: -139, y: 52)
            Image("sticker_ribbon_bow_1", bundle: .pictures).resizable().scaledToFit().frame(width: 84).rotationEffect(.degrees(16)).offset(x: 121, y: 87)
            Text("Miss you!").font(.system(size: 46, weight: .bold)).foregroundStyle(.white).offset(y: 167)
        }
        .shadow(color: .black.opacity(0.55), radius: 5, y: 3)
    }
}

struct PageDots: View {
    let page: Int

    var body: some View {
        HStack(spacing: 7) {
            ForEach(0..<4) { index in
                Capsule()
                    .fill(index == page ? Color.blush : Color.ivory.opacity(0.35))
                    .frame(width: index == page ? 18 : 8, height: 8)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One repeating animation per sprite. No timer or frame updates.
private struct FallingSprites: View {
    let moving: Bool
    @State private var falling = false
    private static let names = [
        "flake_fern", "foil_heart_red", "flake_star", "foil_heart_gold", "foil_star_gold",
        "flake_twelve", "foil_heart_blush", "flake_lace", "foil_heart_violet",
    ]

    var body: some View {
        GeometryReader { proxy in
            ForEach(0..<18) { index in
                let side = CGFloat(26 + index * 17 % 40)
                let duration = Double(10 + index % 5)
                let progress = CGFloat((index * 7 + 2) % 19) / 19
                Image(Self.names[index % Self.names.count])
                    .resizable().scaledToFit().frame(width: side, height: side)
                    .rotationEffect(.degrees(falling ? 105 : -24))
                    .position(x: proxy.size.width * CGFloat((index * 5) % 18 + 1) / 19,
                              y: moving ? (falling ? proxy.size.height + side : -side) : progress * proxy.size.height)
                    .animation(moving ? .linear(duration: duration).repeatForever(autoreverses: false).delay(-duration * progress) : nil, value: falling)
            }
        }
        .onChange(of: moving, initial: true) { _, moving in falling = moving }
    }
}
