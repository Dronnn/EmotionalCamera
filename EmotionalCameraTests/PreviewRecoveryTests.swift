//
//  PreviewRecoveryTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 19.12.2026.
//

#if targetEnvironment(simulator)
import AVFoundation
import QuartzCore
import SwiftUI
import Testing
import UIKit
@testable import EmotionalCamera

@MainActor
@Suite(.serialized)
struct PreviewRecoveryTests {
    private func host(_ engine: CameraEngine) throws -> UIWindow {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.screen.bounds
        window.rootViewController = UIHostingController(rootView: CameraPreview(engine: engine).environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        window.rootViewController?.view.frame = window.bounds
        window.rootViewController?.view.layoutIfNeeded()
        return window
    }

    /// A stop of the display link must be replaced by the fallback without losing the movie.
    @Test func displayLinkStopRecovers() async throws {
        try await recovers { engine in
            await engine.simulatePreviewStop()
        }
    }

    /// Preview slots that never become free must be replaced by the fallback without losing the movie.
    @Test func busyPreviewSlotsRecover() async throws {
        try await recovers { engine in
            await engine.simulatePreviewBusy()
        }
    }

    @Test func healthyPreviewDoesNotRecover() async throws {
        defer { PreviewPresenter.usesFallback = false }
        let engine = try CameraEngine()
        let window = try host(engine)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            PreviewPresenter.usesFallback = false
        }

        try await engine.start(.back, window: nil, withMicrophone: false)
        try await engine.waitForPicture()
        try await Task.sleep(for: .milliseconds(600))
        let start = CACurrentMediaTime()
        try await engine.startRecording(in: .temporaryDirectory, withSound: false, mark: false, trace: RecordingTrace())
        try await Task.sleep(for: .seconds(3))
        #expect(!PreviewPresenter.usesFallback)
        let url = try await engine.finishRecording()
        let elapsed = CACurrentMediaTime() - start
        await engine.stop()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(await Recordings.isPlayable(url))
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(duration > elapsed - 0.75, "duration \(duration) s of \(elapsed) s")
    }

    private func recovers(_ fault: @MainActor (CameraEngine) async -> Void) async throws {
        defer { PreviewPresenter.usesFallback = false }
        let engine = try CameraEngine()
        let window = try host(engine)
        defer {
            window.isHidden = true
            window.rootViewController = nil
            PreviewPresenter.usesFallback = false
        }

        try await engine.start(.back, window: nil, withMicrophone: false)
        try await engine.waitForPicture()
        try await Task.sleep(for: .milliseconds(600))
        try await engine.startRecording(in: .temporaryDirectory, withSound: false, mark: false, trace: RecordingTrace())
        // Let the movie start before the fault, as on the phone.
        try await Task.sleep(for: .milliseconds(600))
        let faulted = CACurrentMediaTime()
        await fault(engine)
        try await Task.sleep(for: .seconds(1.5))
        #expect(PreviewPresenter.usesFallback)
        var oldest = 0.0
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(50))
            let age = await engine.shownAge
            oldest = max(oldest, age)
        }
        #expect(oldest < 0.5, "oldest shown picture \(oldest) s")
        let recorded = CACurrentMediaTime() - faulted
        let url = try await engine.finishRecording()
        await engine.stop()
        defer { try? FileManager.default.removeItem(at: url) }
        #expect(await Recordings.isPlayable(url))
        let duration = try await AVURLAsset(url: url).load(.duration).seconds
        #expect(duration > recorded - 0.25, "duration \(duration) s of \(recorded) s after the fault")
    }
}
#endif
