//
//  Pro.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation
import Observation
import StoreKit

/// One purchase opens everything for ever.
@Observable
final class Pro {
    static let id = "com.mrmaier.EmotionalCamera.pro"

    private(set) var isOwned: Bool
    private(set) var product: Product?

    var price: String? {
        #if TEST_PURCHASE
        product?.displayPrice ?? "$9.99"
        #else
        product?.displayPrice
        #endif
    }

    init() {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["SIMULATED_PRO"] == "1" {
            isOwned = true
            return
        }
        #endif
        // The last known state, so that the watermark doesn't flash while the App Store answers.
        isOwned = UserDefaults.standard.bool(forKey: "pro")
    }

    init(isOwned: Bool) {
        self.isOwned = isOwned
    }

    /// Follows purchases and refunds, also those made on other devices.
    func watch() async {
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["SIMULATED_PRO"] == "1" { return }
        #endif
        await refresh()
        for await update in Transaction.updates {
            if case let .verified(transaction) = update { await transaction.finish() }
            await refresh()
        }
    }

    func refresh() async {
        #if !TEST_PURCHASE
        var found = false
        for await case let .verified(transaction) in Transaction.currentEntitlements where transaction.productID == Self.id && transaction.revocationDate == nil {
            found = true
        }
        set(found)
        #endif
    }

    private func set(_ value: Bool) {
        isOwned = value
        UserDefaults.standard.set(value, forKey: "pro")
    }

    func load() async {
        if product == nil { product = try? await Product.products(for: [Self.id]).first }
    }

    /// - Returns: false when the person has to wait for an approval or changed their mind.
    func complete(_ result: Product.PurchaseResult) async throws -> Bool {
        guard case let .success(verification) = result else { return false }
        let transaction = try verification.payloadValue
        await transaction.finish()
        set(true)
        return true
    }

    func restore() async throws {
        try await AppStore.sync()
        await refresh()
    }

    #if TEST_PURCHASE
    /// Builds for trying the app on a device before the purchase exists in the App Store.
    func toggleForTesting() { set(!isOwned) }
    #endif
}
