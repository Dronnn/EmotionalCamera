//
//  CameraModel.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import CoreGraphics
import CoreMedia
import CoreMotion
import Observation
import Photos
import UIKit

@Observable
final class CameraModel {
    enum Phase: Equatable {
        /// The first launch: explains why the camera and the microphone are needed.
        case welcome
        case starting
        case ready
        case recording(since: Date)
        case saving
        case result(URL)
        case denied
        case failed
    }

    private(set) var phase = Phase.starting
    private(set) var position = AVCaptureDevice.Position.front
    private(set) var hasMicrophone = false
    var isSoundOn = true

    /// Chosen look for every active effect, in the order they were added.
    private(set) var active: [(effect: Effect, look: Int)] = []
    /// One setting for all active effects.
    var tuning = EffectTuning() {
        didSet { Task { [tuning] in await engine?.setTuning(tuning) } }
    }

    /// The other camera in a window over the picture.
    private(set) var isWindowOn = false
    private(set) var window = SelfieWindow.start

    /// Stickers and captions, the last one is on top.
    private(set) var items: [OverlayItem] = []
    private var selected: Layer?
    var selection: OverlayItem.ID? {
        if case let .item(id) = selected { id } else { nil }
    }

    private(set) var bell: Bell?
    var isBellSelected: Bool { selected == .bell }
    private var motion: CMMotionManager?
    private var lastShake = 0.0
    private var loading: Task<Void, Never>?
    private var moving: Layer?

    private enum Layer: Equatable {
        case window, bell
        case item(OverlayItem.ID)
    }

    let engine: CameraEngine?

    init() {
        engine = try? CameraEngine()
        if engine == nil { phase = .failed }
        #if targetEnvironment(simulator)
        let names = ProcessInfo.processInfo.environment["SIMULATED_EFFECTS"]?.split(separator: ",") ?? []
        for effect in Effect.library where names.contains(Substring(effect.id)) { choose(0, of: effect) }
        isWindowOn = names.contains("window")
        #endif
    }

    var isRecording: Bool {
        if case .recording = phase { true } else { false }
    }

    var isCameraVisible: Bool { phase == .ready || isRecording }

    // MARK: - Camera

    /// The system asks only after the person has read why.
    func welcomeOrStart() async {
        #if targetEnvironment(simulator)
        if let state = ProcessInfo.processInfo.environment["SIMULATED_ACCESS"], phase == .starting {
            if state == "unknown" { phase = .welcome; return }
            if state == "denied" { phase = .denied; return }
        }
        #else
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            phase = .welcome
            return
        }
        #endif
        if phase != .welcome, phase != .denied || canStart { await start() }
    }

    private var canStart: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized
        #endif
    }

    func start() async {
        guard let engine else { return }
        // The camera rests while a result is played.
        if case .result = phase { return }
        #if !targetEnvironment(simulator)
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            phase = .denied
            return
        }
        hasMicrophone = await AVCaptureDevice.requestAccess(for: .audio)
        #else
        hasMicrophone = ProcessInfo.processInfo.environment["SIMULATED_ACCESS"] != "silent"
        #endif
        do {
            try await engine.start(position, window: isWindowOn ? window : nil, withMicrophone: hasMicrophone)
            if [.welcome, .starting, .denied].contains(phase) { phase = .ready }
            listenForShakes()
        } catch {
            phase = .failed
        }
    }

    func suspend() async {
        motion?.stopAccelerometerUpdates()
        await stopRecording()
        await engine?.stop()
    }

    func flip() async {
        guard phase == .ready else { return }
        position = position == .front ? .back : .front
        await start()
    }

    func toggleWindow() async {
        guard phase == .ready, CameraEngine.supportsWindow else { return }
        isWindowOn.toggle()
        // The window is for the selfie camera; the two can be swapped afterwards.
        if isWindowOn { position = .back }
        await start()
    }

    // MARK: - Gestures

    private func layer(at point: SIMD2<Float>) -> Layer? {
        if let item = items.last(where: { $0.placement.contains(point, aspect: $0.aspect, slack: 0.04) }) { return .item(item.id) }
        if let bell, bell.position(at: Self.now).contains(point, aspect: 1, slack: 0.04) { return .bell }
        return isWindowOn && window.contains(point, aspect: SelfieWindow.aspect, slack: 0.04) ? .window : nil
    }

    func beginMoving(at point: SIMD2<Float>) {
        // Fingers beside a small selected item still move it.
        moving = layer(at: point) ?? selected
        if moving == .bell { selected = .bell }
        if case let .item(id) = moving { select(id) }
    }

    func move(_ change: GestureLayer.Change) {
        func moved(_ placement: Placement, _ widths: ClosedRange<Float>) -> Placement {
            placement.moved(by: change.translation, scaledBy: change.scale, rotatedBy: change.rotation, around: change.anchor,
                            widths: widths, height: Renderer.height)
        }
        switch moving {
        case .bell:
            if let bell { moveBell(to: moved(bell.placement, OverlayItem.widths)) }
        case .window:
            window = moved(window, SelfieWindow.widths)
            Task { [window] in await engine?.setWindow(window) }
        case let .item(id):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].placement = moved(items[index].placement, OverlayItem.widths)
            applyItems()
        case nil:
            break
        }
    }

    /// The handle of the selection: turns and scales around the centre.
    func turnSelected(scaledBy scale: Float, rotatedBy angle: Float) {
        func turned(_ placement: Placement) -> Placement {
            placement.moved(by: .zero, scaledBy: scale, rotatedBy: angle, around: placement.center,
                            widths: OverlayItem.widths, height: Renderer.height)
        }
        if isBellSelected, let bell {
            moveBell(to: turned(bell.placement))
        } else if let index = items.firstIndex(where: { $0.id == selection }) {
            items[index].placement = turned(items[index].placement)
            applyItems()
        }
    }

    func endMoving() {
        moving = nil
    }

    /// Selects the touched item. A second tap on a caption opens it for editing.
    func tap(at point: SIMD2<Float>) -> Caption? {
        let touched = layer(at: point)
        if touched == .bell {
            selected = .bell
            ringBell()
            return nil
        }
        guard !isRecording else { return nil }
        guard case let .item(id) = touched else {
            selected = nil
            return nil
        }
        defer { select(id) }
        if selection == id, case let .text(caption) = selectedItem?.content { return caption }
        return nil
    }

    // MARK: - Bell

    static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    private func moveBell(to placement: Placement) {
        guard var bell else { return }
        bell.move(to: placement, at: Self.now)
        self.bell = bell
        Task { [bell] in await engine?.setBell(bell, strike: false) }
    }

    func ringBell() {
        guard var bell else { return }
        bell.strike(at: Self.now)
        self.bell = bell
        Task { [bell] in await engine?.setBell(bell, strike: true) }
    }

    private func listenForShakes() {
        guard bell != nil, isCameraVisible, motion?.isAccelerometerActive != true else { return }
        let manager = motion ?? CMMotionManager()
        guard manager.isAccelerometerAvailable else { return }
        motion = manager
        manager.accelerometerUpdateInterval = 1.0 / 30
        manager.startAccelerometerUpdates(to: .main) { [weak self] sample, _ in
            guard let a = sample?.acceleration, a.x * a.x + a.y * a.y + a.z * a.z > 4 else { return }
            MainActor.assumeIsolated {
                guard let self, self.motion?.isAccelerometerActive == true, Self.now - self.lastShake > 0.32 else { return }
                self.lastShake = Self.now
                self.ringBell()
            }
        }
    }

    // MARK: - Stickers and captions

    var selectedItem: OverlayItem? {
        items.first { $0.id == selection }
    }

    /// Selects an item and brings it to the front.
    private func select(_ id: OverlayItem.ID) {
        selected = .item(id)
        guard let index = items.firstIndex(where: { $0.id == id }), index != items.count - 1 else { return }
        items.append(items.remove(at: index))
        applyItems()
    }

    func look(of sticker: Sticker) -> Int? {
        for case let .sticker(id, look) in items.map(\.content) where id == sticker.id { return look }
        return nil
    }

    /// Adds the sticker with a random look, or removes all its copies.
    func toggle(_ sticker: Sticker) {
        if look(of: sticker) == nil {
            add(sticker, look: .random(in: sticker.looks.indices))
        } else {
            items.removeAll { if case .sticker(sticker.id, _) = $0.content { true } else { false } }
            applyItems()
        }
    }

    func add(_ sticker: Sticker, look: Int) {
        guard let image = sticker.image(look: look) else { return }
        add(.sticker(id: sticker.id, look: look), image: image, width: 0.3)
    }

    /// Adds a caption or, when one is being edited, updates it. An empty text removes it.
    func set(_ caption: Caption, isNew: Bool) {
        let image = caption.image()
        if isNew {
            if let image { add(.text(caption), image: image, width: min(0.8, Float(image.width) / 1500)) }
        } else if let image, let index = items.firstIndex(where: { $0.id == selection }) {
            items[index].placement.width *= Float(image.width) / Float(items[index].image.width)
            items[index].content = .text(caption)
            items[index].image = image
            items[index].version += 1
            applyItems()
        } else {
            removeSelected()
        }
    }

    func removeSelected() {
        if isBellSelected {
            toggle(Effect.bell)
            return
        }
        items.removeAll { $0.id == selection }
        selected = nil
        applyItems()
    }

    private func add(_ content: OverlayItem.Content, image: CGImage, width: Float) {
        // Each new item is a little aside, so copies don't hide each other.
        let step = Float(items.count % 5) * 0.04
        let item = OverlayItem(content: content, image: image, placement: Placement(center: [0.42 + step, 0.75 + step], width: width))
        items.append(item)
        selected = .item(item.id)
        applyItems()
    }

    private func applyItems() {
        let layers = items.map { OverlayLayer(key: .init(id: $0.id, version: $0.version), image: $0.image, placement: $0.placement) }
        Task { await engine?.setOverlay(layers) }
    }

    // MARK: - Effects

    func look(of effect: Effect) -> Int? {
        active.first { $0.effect.id == effect.id }?.look
    }

    /// Turns the effect on with a random look, or off.
    func toggle(_ effect: Effect) {
        if let index = active.firstIndex(where: { $0.effect.id == effect.id }) {
            active.remove(at: index)
            if effect.id == Effect.bell.id {
                motion?.stopAccelerometerUpdates()
                bell = nil
                if isBellSelected { selected = nil }
                if moving == .bell { moving = nil }
            }
            applyEffects()
        } else {
            choose(.random(in: effect.looks.indices), of: effect)
        }
    }

    func choose(_ look: Int, of effect: Effect) {
        if let index = active.firstIndex(where: { $0.effect.id == effect.id }) {
            active[index].look = look
        } else {
            active.append((effect, look))
        }
        if effect.id == Effect.bell.id {
            if bell == nil { bell = Bell(at: Self.now) }
            selected = .bell
            listenForShakes()
        }
        applyEffects()
    }

    private func applyEffects() {
        let emitters = active.flatMap { $0.effect.looks[$0.look].emitters }
        loading?.cancel()
        loading = Task { [engine, bell] in
            try? await engine?.setEffects(emitters, bell: bell)
        }
    }

    // MARK: - Recording

    func startRecording() async {
        guard let engine, phase == .ready else { return }
        phase = .recording(since: .now)
        await loading?.value
        guard isRecording else { return }
        do {
            try await engine.startRecording(withSound: isSoundOn && hasMicrophone)
        } catch {
            phase = .ready
        }
    }

    func stopRecording() async {
        guard let engine, isRecording else { return }
        phase = .saving
        do {
            let url = try await engine.finishRecording()
            motion?.stopAccelerometerUpdates()
            await engine.stop()
            phase = .result(url)
        } catch {
            phase = .ready
        }
    }

    func discardResult() async {
        guard case let .result(url) = phase else { return }
        try? FileManager.default.removeItem(at: url)
        phase = .starting
        await start()
    }

    enum Saving {
        case saved, noAccess, failed
    }

    func saveToPhotos(_ url: URL) async -> Saving {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return .noAccess }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
