//
//  CameraModel.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Observation
import Photos

@Observable
final class CameraModel {
    enum Phase: Equatable {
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
    private var isMovingWindow = false

    let engine: CameraEngine?

    init() {
        engine = try? CameraEngine()
        if engine == nil { phase = .failed }
        #if targetEnvironment(simulator)
        let names = ProcessInfo.processInfo.environment["SIMULATED_EFFECTS"]?.split(separator: ",") ?? []
        for effect in Effect.library where names.contains(Substring(effect.id)) { choose(0, of: effect) }
        #endif
    }

    var isRecording: Bool {
        if case .recording = phase { true } else { false }
    }

    // MARK: - Camera

    func start() async {
        guard let engine else { return }
        #if !targetEnvironment(simulator)
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            phase = .denied
            return
        }
        hasMicrophone = await AVCaptureDevice.requestAccess(for: .audio)
        #endif
        do {
            try await engine.start(position, window: isWindowOn ? window : nil, withMicrophone: hasMicrophone)
            if phase == .starting || phase == .denied { phase = .ready }
        } catch {
            phase = .failed
        }
    }

    func suspend() async {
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
        await start()
    }

    // MARK: - Gestures

    func beginMoving(at point: SIMD2<Float>) {
        isMovingWindow = isWindowOn && window.contains(point, aspect: SelfieWindow.aspect, slack: 0.04)
    }

    func move(_ change: GestureLayer.Change) {
        guard isMovingWindow else { return }
        window = window.moved(by: change.translation, scaledBy: change.scale, rotatedBy: change.rotation, around: change.anchor,
                              widths: SelfieWindow.widths, height: Renderer.height)
        Task { [window] in await engine?.setWindow(window) }
    }

    func endMoving() {
        isMovingWindow = false
    }

    // MARK: - Effects

    func look(of effect: Effect) -> Int? {
        active.first { $0.effect.id == effect.id }?.look
    }

    /// Turns the effect on with a random look, or off.
    func toggle(_ effect: Effect) {
        if let index = active.firstIndex(where: { $0.effect.id == effect.id }) {
            active.remove(at: index)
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
        applyEffects()
    }

    private func applyEffects() {
        let emitters = active.flatMap { $0.effect.looks[$0.look].emitters }
        Task { try? await engine?.setEffects(emitters) }
    }

    // MARK: - Recording

    func startRecording() async {
        guard let engine, phase == .ready else { return }
        phase = .recording(since: .now)
        do {
            try await engine.startRecording(withSound: isSoundOn)
        } catch {
            phase = .ready
        }
    }

    func stopRecording() async {
        guard let engine, isRecording else { return }
        phase = .saving
        do {
            phase = .result(try await engine.finishRecording())
        } catch {
            phase = .ready
        }
    }

    func discardResult() {
        if case let .result(url) = phase { try? FileManager.default.removeItem(at: url) }
        phase = .ready
    }

    func saveToPhotos(_ url: URL) async -> Bool {
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return false }
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }
            return true
        } catch {
            return false
        }
    }
}
