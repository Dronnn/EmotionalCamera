//
//  EmotionalCameraApp.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation
import LockedCameraCapture
import SwiftUI
import TipKit

@main
struct EmotionalCameraApp: App {
    @State private var model = CameraModel()
    @State private var locked = LockedVideos()

    init() {
        if ProcessInfo.processInfo.environment["DISABLE_TIPS"] == "1" { Tips.hideAllTipsForTesting() }
        try? Tips.configure()
    }

    var body: some Scene {
        WindowGroup {
            CameraView(model: model)
                .preferredColorScheme(.dark)
                .onContinueUserActivity(NSUserActivityTypeLockedCameraCapture) { activity in
                    guard let name = activity.userInfo?["video"] as? String else { return }
                    if case let .result(url) = model.phase, url.lastPathComponent == name { return }
                    locked.requested = name
                }
                .task {
                    for await update in LockedCameraCaptureManager.shared.sessionContentUpdates {
                        switch update {
                        case let .initial(urls): locked.videos += await LockedVideos.collect(urls, includePrevious: true)
                        case let .added(url): locked.videos += await LockedVideos.collect([url], includePrevious: false)
                        case .removed: break
                        @unknown default: break
                        }
                    }
                }
                .task { await model.pro.watch() }
                .task(id: resultToShow) {
                    guard let url = resultToShow else { return }
                    locked.videos.removeAll { $0 == url }
                    locked.requested = nil
                    await model.showResult(url)
                }
        }
    }

    private var resultToShow: URL? {
        if model.phase == .ready || model.phase == .denied { return locked.next }
        if case .result = model.phase, locked.requested != nil { return locked.next }
        return nil
    }
}
