//
//  TestSupport.swift
//  EmotionalCameraTests
//
//  Created by Andrew Maier on 16.12.2026.
//

import Testing
@testable import EmotionalCamera

/// Waits until the camera engine has finished the effects or frames queued so far.
@MainActor
func waitForEngine(_ camera: CameraModel) async {
    await Task.yield()
    await camera.engine?.setOverlay([])
}

/// Polls a condition until it becomes true or the timeout passes.
@MainActor
func waitUntil(timeout: Duration = .seconds(30), _ condition: () async -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + timeout
    while !(await condition()) {
        if ContinuousClock.now >= deadline { return false }
        try? await Task.sleep(for: .milliseconds(16))
    }
    return true
}
