//
//  CameraIntent.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AppIntents
import Foundation

/// The controls and the locked camera have no access to the app's defaults.
struct CameraIntent: CameraCaptureIntent {
    nonisolated struct AppContext: Codable, Equatable, Sendable {
        struct Look: Codable, Equatable, Sendable {
            let id: String
            let index: Int
        }

        var selfie: Bool
        var looks: [Look] = []
        var amount: Float?
        var size: Float?
        var depth: Float?
        var sound: Float?
        var speed: Float?
        var frame: Look?
        var isPro: Bool?
    }

    static let title: LocalizedStringResource = "Open camera"
    static let openAppWhenRun = true
    @available(iOS 26, *)
    static var supportedModes: IntentModes { .foreground }
    static let requested = Notification.Name("CameraRequested")

    @Parameter(title: "Selfie", default: false)
    var selfie: Bool

    init() {}

    init(selfie: Bool) {
        self.selfie = selfie
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        var context = try await Self.appContext ?? AppContext(selfie: selfie)
        context.selfie = selfie
        try await Self.updateAppContext(context)
        NotificationCenter.default.post(name: Self.requested, object: selfie)
        return .result()
    }
}
