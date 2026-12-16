import Metal
import QuartzCore
import UIKit

/// UIKit owns the link. Its callback only hands off an already acquired drawable.
@MainActor
final class PreviewPresenter: NSObject, @preconcurrency CAMetalDisplayLinkDelegate {
    private let link: CAMetalDisplayLink
    private let engine: CameraEngine
    private var maximum = 0
    private var running = false
    private var moving = false

    init(layer: CAMetalLayer, engine: CameraEngine) {
        self.engine = engine
        link = CAMetalDisplayLink(metalLayer: layer)
        super.init()
        // Leave one interval for submission and another for the GPU.
        link.preferredFrameLatency = 2
        link.delegate = self
        link.isPaused = true
        link.add(to: .main, forMode: .common)
        let center = NotificationCenter.default
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            center.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
        }
        Task { await engine.attach(self) }
    }

    func invalidate() {
        link.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    func setVisible(maximum: Int) {
        guard maximum != self.maximum else { return }
        self.maximum = maximum
        update()
    }

    func setRunning(_ running: Bool, moving: Bool) {
        self.running = running
        self.moving = moving
        update()
    }

    @objc private nonisolated func powerChanged() {
        Task { @MainActor in update() }
    }

    private func update() {
        guard running, maximum > 0 else {
            link.isPaused = true
            return
        }
        let power = ProcessInfo.processInfo
        let cool = power.thermalState == .nominal || power.thermalState == .fair
        let fast = moving && maximum >= 120 && cool && !power.isLowPowerModeEnabled
        let rate: Float = fast ? 120 : 60
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: rate, preferred: rate)
        link.isPaused = false
    }

    func metalDisplayLink(_ link: CAMetalDisplayLink, needsUpdate update: CAMetalDisplayLink.Update) {
        engine.display(Refresh(drawable: update.drawable, target: update.targetPresentationTimestamp,
                               fast: link.preferredFrameRateRange.maximum > 60), from: self)
    }

    /// Ownership passes once to the engine queue. No UIKit work happens there.
    nonisolated struct Refresh: @unchecked Sendable {
        let drawable: any CAMetalDrawable
        let target: Double
        let fast: Bool
    }
}
