//
//  SlowCameraTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 19.12.2026.
//

import AVFoundation
import QuartzCore
import Testing
import UIKit
@testable import EmotionalCamera

#if targetEnvironment(simulator)
@MainActor
struct SlowCameraTests {
    /// The first movie frames come later than the live picture has moved on. The screen must still follow the camera.
    @Test(arguments: [0.05, 0.08, 0.12])
    func pictureMovesWhileRecording(delay: Double) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        let view = CameraPreview.MetalView(frame: window.bounds)
        let layer = try #require(view.layer as? CAMetalLayer)
        layer.device = MTLCreateSystemDefaultDevice()
        layer.framebufferOnly = false
        layer.drawableSize = CGSize(width: Renderer.width, height: Renderer.heightInPixels)
        let engine = try CameraEngine()
        let presenter = PreviewPresenter(layer: layer, engine: engine)
        view.presenter = presenter
        window.addSubview(view)
        window.isHidden = false
        view.active = true
        defer {
            presenter.invalidate()
            window.isHidden = true
        }

        await engine.simulateSlowCamera(delay: delay)
        try await engine.start(.back, window: nil, withMicrophone: false)
        try await engine.waitForPicture()
        try await Task.sleep(for: .milliseconds(500))
        try await engine.startRecording(in: .temporaryDirectory, withSound: false, mark: false, trace: RecordingTrace())
        var oldest = 0.0
        try await Task.sleep(for: .seconds(1))
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(100))
            oldest = max(oldest, await engine.shownAge)
        }
        let url = try await engine.finishRecording()
        await engine.stop()
        try? FileManager.default.removeItem(at: url)
        print("OLDEST delay=\(delay) age=\(oldest)")
        #expect(oldest < 0.5)
    }
}
#endif
