//
//  ProView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Pictures
import StoreKit
import SwiftUI

struct ProView: View {
    let pro: Pro
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase
    @State private var isBusy = false
    @State private var isLoaded = false
    @State private var problem: LocalizedStringResource?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("welcome_selfie", bundle: .pictures)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 430, alignment: .top)
                    .frame(height: 300, alignment: .bottom)
                    .frame(maxWidth: .infinity)
                    .clipped()
                    .overlay { LinearGradient(colors: [.clear, .clear, .midnight], startPoint: .top, endPoint: .bottom) }
                    .accessibilityHidden(true)
                VStack(spacing: 18) {
                    Text("EmotionalCam Pro").font(.system(size: 28, weight: .bold))
                    VStack(alignment: .leading, spacing: 12) {
                        line("No watermark on new videos")
                        line("Every effect, now and later")
                        line("Every sticker, frame and font")
                        line("Record and save in 4K")
                    }
                    VStack(spacing: 10) {
                        Button(action: buy) {
                            if isBusy || !isLoaded {
                                ProgressView().tint(.midnight)
                            } else if let price = pro.price {
                                Text("Get Pro for \(price)")
                            } else {
                                Text("Try again")
                            }
                        }
                        .buttonStyle(WideButtonStyle(isMain: true))
                        .accessibilityIdentifier("buy")
                        Button("Keep the free version") { dismiss() }
                            .font(.system(size: 15, weight: .semibold))
                            .frame(minHeight: 44)
                    }
                    .disabled(isBusy)
                    VStack(spacing: 6) {
                        Text(isLoaded && pro.price == nil ? "The App Store is not available now." : "Pay once, keep it for ever. No subscription.")
                            .foregroundStyle(Color.ivory.opacity(0.7))
                        Button("Restore purchase", action: restore)
                            .foregroundStyle(Color.blush)
                            .frame(minHeight: 44)
                            .disabled(isBusy)
                        HStack(spacing: 20) {
                            Link("Privacy Policy", destination: .privacyPolicy)
                            Link("Support", destination: .support)
                        }
                        .foregroundStyle(Color.ivory.opacity(0.7))
                        .frame(minHeight: 44)
                    }
                    .font(.system(size: 13))
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .overlay(alignment: .topLeading) {
            Button("Close", systemImage: "xmark") { dismiss() }
                .labelStyle(.iconOnly)
                .buttonStyle(GlyphButtonStyle())
                .padding(14)
        }
        .foregroundStyle(Color.ivory)
        .multilineTextAlignment(.center)
        .presentationBackground(Color.midnight)
        .task {
            await pro.load()
            isLoaded = true
        }
        .onChange(of: pro.isOwned) { _, isOwned in
            if isOwned { dismiss() }
        }
        .alert("The purchase did not go through", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK", role: .cancel) {}
        } message: {
            if let problem { Text(problem) }
        }
    }

    private func line(_ text: LocalizedStringResource) -> some View {
        Label {
            Text(text).font(.system(size: 16))
        } icon: {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.blush)
                .frame(width: 26, height: 26)
                .background(Color.blush.opacity(0.2), in: .circle)
        }
    }

    private func buy() {
        guard !isBusy, isLoaded else { return }
        #if TEST_PURCHASE
        if pro.product == nil {
            pro.toggleForTesting()
            return
        }
        #endif
        isBusy = true
        Task {
            defer { isBusy = false }
            guard let product = pro.product else {
                isLoaded = false
                await pro.load()
                isLoaded = true
                return
            }
            do {
                let result = try await purchase(product)
                if case .pending = result { problem = "It waits for an approval. Pro opens by itself after that." }
                _ = try await pro.complete(result)
            } catch {
                problem = "Nothing was charged. Please try again."
            }
        }
    }

    private func restore() {
        isBusy = true
        Task {
            defer { isBusy = false }
            do {
                try await pro.restore()
                if !pro.isOwned { problem = "There is no Pro purchase on this Apple Account." }
            } catch StoreKitError.userCancelled {
            } catch {
                problem = "The App Store is not available now."
            }
        }
    }
}
