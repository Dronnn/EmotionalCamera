import Metal
import QuartzCore
import UIKit

/// UIKit owns the link. Its callback only hands off an already acquired drawable.
@MainActor
final class PreviewPresenter: NSObject, @preconcurrency CAMetalDisplayLinkDelegate {
    /// Process-wide once the preview had to fall back to CADisplayLink.
    static var usesFallback = false

    private let layer: CAMetalLayer
    private let engine: CameraEngine
    private var link: CAMetalDisplayLink?
    private var displayLink: CADisplayLink?
    private let drawQueue = DispatchQueue(label: "preview.drawables", qos: .userInteractive)
    private var maximum = 0
    private var running = false
    private var moving = false
    private var liveSince: Double?
    private var requesting = false
    private var invalidated = false
    var onRecover: (() -> Void)?

    init(layer: CAMetalLayer, engine: CameraEngine) {
        self.layer = layer
        self.engine = engine
        super.init()
        if Self.usesFallback {
            let link = CADisplayLink(target: self, selector: #selector(fallbackTick(_:)))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            displayLink = link
        } else {
            let link = CAMetalDisplayLink(metalLayer: layer)
            // Leave one interval for submission and another for the GPU.
            link.preferredFrameLatency = 2
            link.delegate = self
            link.isPaused = true
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        let center = NotificationCenter.default
        for name in [ProcessInfo.thermalStateDidChangeNotification, .NSProcessInfoPowerStateDidChange] {
            center.addObserver(self, selector: #selector(powerChanged), name: name, object: nil)
        }
        Task { [weak self] in
            guard let self, !self.invalidated else { return }
            await engine.attach(self)
        }
    }

    func invalidate() {
        invalidated = true
        link?.delegate = nil
        link?.invalidate()
        link = nil
        displayLink?.invalidate()
        displayLink = nil
        onRecover = nil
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
        let active = running && maximum > 0
        if active {
            if liveSince == nil { liveSince = CACurrentMediaTime() }
        } else {
            liveSince = nil
        }
        guard active else {
            link?.isPaused = true
            displayLink?.isPaused = true
            return
        }
        if let displayLink {
            displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 60, preferred: 60)
            displayLink.isPaused = false
            return
        }
        guard let link else { return }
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

    /// Takes at most one drawable at a time off the main and camera queues.
    @objc private func fallbackTick(_ link: CADisplayLink) {
        guard !invalidated, !requesting else { return }
        requesting = true
        let target = link.targetTimestamp + link.duration
        let layer = Drawables(layer: layer)
        let engine = engine
        drawQueue.async { [weak self] in
            let refresh = layer.layer.nextDrawable().map { Refresh(drawable: $0, target: target, fast: false) }
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.requesting = false
                guard let refresh, !self.invalidated else { return }
                engine.display(refresh, from: self)
            }
        }
    }

    func recover() async {
        // After a pause of the main thread the pictures come back by themselves.
        try? await Task.sleep(for: .milliseconds(100))
        guard await engine.isPreviewStopped, !Self.usesFallback, !invalidated, let liveSince,
              CACurrentMediaTime() - liveSince >= 0.5 else { return }
        Self.usesFallback = true
        onRecover?()
    }

    #if targetEnvironment(simulator)
    /// Fault hook: stops the active link as if the system stopped calling it.
    func simulateStop() {
        link?.delegate = nil
        link?.invalidate()
        link = nil
        displayLink?.invalidate()
        displayLink = nil
    }
    #endif

    /// Ownership passes once to the engine queue. No UIKit work happens there.
    nonisolated struct Refresh: @unchecked Sendable {
        let drawable: any CAMetalDrawable
        let target: Double
        let fast: Bool
    }

    /// The layer is only used on the draw queue, one request at a time.
    private nonisolated struct Drawables: @unchecked Sendable {
        let layer: CAMetalLayer
    }
}
