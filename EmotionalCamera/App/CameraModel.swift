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
import Foundation
#if LOCKED_CAPTURE
import LockedCameraCapture
#else
import TipKit
#endif
import OSLog
import Observation
import Photos
import SwiftUI
import UIKit

@Observable
final class CameraModel {
    enum Phase: Equatable {
        #if !LOCKED_CAPTURE
        /// The first launch: explains why the camera and the microphone are needed.
        case welcome
        #endif
        case starting
        case ready
        case recording(since: Date)
        case saving
        case result(URL)
        case denied
        case failed
    }

    private(set) var phase = Phase.starting
    #if LOCKED_CAPTURE
    private(set) var isPro = false
    #else
    let pro: Pro
    var isPro: Bool { pro.isOwned }
    var showsPro = false
    #endif
    /// Recording has to wait until paid things are off or bought.
    var asksToTurnOffPaid = false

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
    /// The last picture. It hides the cameras while they change.
    private(set) var cover: CGImage?
    private var isSwitching = false
    private var starting = false
    private var suspended = false
    private var revision = 0
    private var attempt: Task<Void, Never>?
    private static let log = Logger(subsystem: "EmotionalCamera", category: "recording")
    /// Between the touch and the first recorded frame: effects and frames may still be loading.
    private(set) var isPreparing = false
    private var stopsWhenPrepared = false
    private var finishing: Task<Void, Never>?
    private var observers: [any NSObjectProtocol] = []
    /// The writer stopped, usually because the storage is full.
    var lostRecording = false
    private var wantsUltraHD = UserDefaults.standard.bool(forKey: "records4K")
    private var ultraHDPositions: Set<AVCaptureDevice.Position>?
    var canRecordUltraHD: Bool { !isWindowOn && ultraHDPositions?.contains(position) == true }
    var resolution: Resolution { isPro && wantsUltraHD && canRecordUltraHD ? .ultraHD : .fullHD }
    private(set) var window = SelfieWindow.start

    private(set) var frame: PictureFrame.Look?
    private var frameChoice: CameraIntent.AppContext.Look?
    private var loadingFrame: Task<Void, Never>?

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

    private(set) var engine = try? CameraEngine()

    #if LOCKED_CAPTURE
    let session: LockedCameraCaptureSession

    init(session: LockedCameraCaptureSession) {
        self.session = session
        if engine == nil { phase = .failed }
    }
    #else
    let launch = Launch.current()
    /// A control can open the camera while a previous video is still on screen.
    private var previousResults: [URL] = []

    init(pro: Pro = Pro()) {
        self.pro = pro
        if launch.isFirst { phase = .welcome }
        if engine == nil { phase = .failed }
        #if targetEnvironment(simulator)
        let names = ProcessInfo.processInfo.environment["SIMULATED_EFFECTS"]?.split(separator: ",") ?? []
        for effect in Effect.library where names.contains(Substring(effect.id)) { choose(0, of: effect) }
        isWindowOn = names.contains("window")
        #endif
    }
    #endif

    var isRecording: Bool {
        if case .recording = phase { true } else { false }
    }

    var isCameraVisible: Bool { phase == .ready || isRecording }

    // MARK: - Camera

    func welcomeOrStart() async {
        suspended = false
        guard phase == .starting || phase == .ready || phase == .denied else { return }
        #if targetEnvironment(simulator) && !LOCKED_CAPTURE
        if let state = ProcessInfo.processInfo.environment["SIMULATED_ACCESS"] {
            if state == "unknown", phase == .starting { phase = .welcome; return }
            if state == "denied" { phase = .denied; return }
        }
        #elseif !LOCKED_CAPTURE
        if AVCaptureDevice.authorizationStatus(for: .video) == .notDetermined {
            phase = .welcome
            return
        }
        #endif
        await start()
    }

    func start() async {
        if engine == nil { engine = try? CameraEngine() }
        guard let engine, !isRecording, !starting, phase != .saving else { return }
        if phase == .failed { phase = .starting }
        if case .result = phase { return }
        suspended = false
        revision += 1
        let current = revision
        starting = true
        defer { if revision == current { starting = false } }
        let previous = phase
        #if targetEnvironment(simulator)
        hasMicrophone = ProcessInfo.processInfo.environment["SIMULATED_ACCESS"] != "silent"
        #elseif LOCKED_CAPTURE
        guard AVCaptureDevice.authorizationStatus(for: .video) == .authorized else {
            phase = .denied
            return
        }
        hasMicrophone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        #else
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            phase = .denied
            return
        }
        hasMicrophone = await AVCaptureDevice.requestAccess(for: .audio)
        #endif
        guard phase == previous, current == revision else { return }
        listenForInterruptions()
        for simple in [false, true] {
            let camera = position
            if simple {
                isWindowOn = false
                wantsUltraHD = false
            }
            let inset = isWindowOn ? window : nil
            // startRunning can block the capture queue. Keep the deadline on the main actor.
            let (results, sender) = AsyncStream<Bool>.makeStream()
            let work = Task { [hasMicrophone] in
                defer { sender.finish() }
                do {
                    if !simple, ultraHDPositions == nil {
                        let supported = await Task.detached {
                            Set([AVCaptureDevice.Position.front, .back].filter { CameraEngine.supportsUltraHD($0) })
                        }.value
                        try Task.checkCancellation()
                        ultraHDPositions = supported
                    }
                    try await engine.start(camera, window: inset, resolution: resolution, withMicrophone: hasMicrophone, simple: simple)
                    try await engine.waitForPicture()
                    sender.yield(true)
                } catch {
                    Self.log.error("Camera start: \(String(describing: error), privacy: .public)")
                }
            }
            attempt = work
            let timeout = Task {
                try await Task.sleep(for: .seconds(3))
                Self.log.error("Camera timeout, simple=\(simple)")
                work.cancel()
                sender.finish()
            }
            var iterator = results.makeAsyncIterator()
            let ready = await iterator.next() == true
            timeout.cancel()
            work.cancel()
            guard current == revision, phase == previous, !Task.isCancelled else { return }
            attempt = nil
            if camera != position {
                starting = false
                await start()
                return
            }
            if ready {
                phase = .ready
                listenForShakes()
                return
            }
        }
        phase = .failed
        Task { if revision == current { await engine.stop() } }
    }

    /// Calls, other apps and errors of the system: the recording ends at once, so everything before is kept.
    private func listenForInterruptions() {
        guard observers.isEmpty else { return }
        func on(_ name: Notification.Name, resumes: Bool) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                let id = (note.object as? AVCaptureSession).map(ObjectIdentifier.init)
                let detail = String(describing: note.userInfo?[AVCaptureSessionErrorKey])
                Task { @MainActor in
                    Self.log.notice("Capture \(name.rawValue, privacy: .public) \(detail, privacy: .public)")
                    guard let self, !self.suspended, !self.starting else { return }
                    let current = self.revision
                    if let id, await self.engine?.owns(id) != true { return }
                    guard self.revision == current else { return }
                    await self.stopRecording()
                    guard self.revision == current, self.phase == .ready || self.phase == .starting else { return }
                    // A missing interruption-ended notification must not leave the spinner up forever.
                    self.phase = .starting
                    try? await Task.sleep(for: .seconds(resumes ? 1 : 3))
                    guard self.revision == current, self.phase == .starting else { return }
                    await self.start()
                }
            })
        }
        on(AVCaptureSession.wasInterruptedNotification, resumes: false)
        on(AVCaptureSession.interruptionEndedNotification, resumes: true)
        on(AVCaptureSession.runtimeErrorNotification, resumes: true)
        on(AVAudioSession.mediaServicesWereResetNotification, resumes: true)
        observers.append(NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil) { [weak engine] _ in
            Task { await engine?.refreshAudioSettings() }
        })
    }

    func suspend() async {
        suspended = true
        revision += 1
        let current = revision
        attempt?.cancel()
        starting = false
        cover = nil
        motion?.stopAccelerometerUpdates()
        await stopRecording()
        guard revision == current else { return }
        await engine?.stop()
    }

    func openCamera(selfie: Bool) async {
        let requested: AVCaptureDevice.Position = selfie ? .front : .back
        guard !isRecording, phase != .saving else { return }
        #if !LOCKED_CAPTURE
        if case let .result(url) = phase {
            previousResults.append(url)
            position = requested
            phase = .starting
            await start()
            return
        }
        #endif
        guard position != requested else { return }
        await switchCameras { self.position = requested }
    }

    func flip() async {
        guard phase == .ready else { return }
        await openCamera(selfie: position != .front)
    }

    func toggleWindow() async {
        guard phase == .ready, CameraEngine.supportsWindow else { return }
        await switchCameras {
            self.isWindowOn.toggle()
            // The window is for the selfie camera; the two can be swapped afterwards.
            if self.isWindowOn { self.position = .back }
        }
    }

    func toggleResolution() async {
        guard phase == .ready, canRecordUltraHD else { return }
        #if !LOCKED_CAPTURE
        guard isPro else {
            showsPro = true
            return
        }
        #endif
        await switchCameras {
            self.wantsUltraHD.toggle()
            UserDefaults.standard.set(self.wantsUltraHD, forKey: "records4K")
        }
    }

    /// The picture blurs, the cameras change behind it, and the new picture appears when it is ready.
    private func switchCameras(_ change: () -> Void) async {
        guard phase == .ready else {
            change()
            return
        }
        guard !starting, !suspended, !isSwitching, !isPreparing else { return }
        isSwitching = true
        defer { isSwitching = false }
        let current = revision
        let still = await engine?.still()
        guard current == revision else { return }
        withAnimation(.easeOut(duration: 0.2)) { cover = still }
        try? await Task.sleep(for: .milliseconds(200))
        guard current == revision, phase == .ready else { cover = nil; return }
        change()
        await start()
        withAnimation(.easeInOut(duration: 0.4)) { cover = nil }
    }

    // MARK: - Gestures

    private func layer(at point: SIMD2<Float>) -> Layer? {
        if let item = items.last(where: { $0.placement.contains(point, aspect: $0.aspect, slack: 0.04) }) { return .item(item.id) }
        let hitsWindow = isWindowOn && window.contains(point, aspect: SelfieWindow.aspect, slack: 0.04)
        if frame != nil, hitsWindow { return .window }
        if let bell, frame?.contains(point) != false, bellPlacement(bell.position(at: bellTime)).contains(point, aspect: 1, slack: 0.04) { return .bell }
        return hitsWindow ? .window : nil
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
            if let bell { moveBell(to: moved(bellPlacement(bell.placement), OverlayItem.widths)) }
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
            moveBell(to: turned(bellPlacement(bell.placement)))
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
    var bellTime: Double { engine?.clock.timeline.effectTime(at: Self.now) ?? 0 }

    func bellPlacement(_ placement: Placement) -> Placement {
        frame?.picture(placement) ?? placement
    }

    private func moveBell(to placement: Placement) {
        guard var bell else { return }
        bell.move(to: frame?.inScene(placement) ?? placement, at: bellTime)
        self.bell = bell
        Task { [bell] in await engine?.setBell(bell, strike: false) }
    }

    func ringBell() {
        guard var bell else { return }
        bell.strike(at: bellTime)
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
            update(index, with: caption, image: image)
        } else {
            removeSelected()
        }
    }

    private func update(_ index: Int, with caption: Caption, image: CGImage) {
        items[index].placement.width *= Float(image.width) / Float(items[index].image.width)
        items[index].content = .text(caption)
        items[index].image = image
        items[index].version += 1
        applyItems()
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

    // MARK: - Picture frames

    func look(of frame: PictureFrame) -> Int? {
        frameChoice?.id == frame.id ? frameChoice?.index : nil
    }

    func toggle(_ frame: PictureFrame) {
        setFrame(look(of: frame) == nil ? .init(id: frame.id, index: 0) : nil)
    }

    func choose(_ look: Int, of frame: PictureFrame) {
        setFrame(.init(id: frame.id, index: look))
    }

    private func setFrame(_ choice: CameraIntent.AppContext.Look?) {
        guard frameChoice != choice else { return }
        if let choice, let frame = PictureFrame.library.first(where: { $0.id == choice.id }), frame.looks.indices.contains(choice.index) {
            frameChoice = choice
            self.frame = frame.looks[choice.index]
        } else {
            frameChoice = nil
            frame = nil
        }
        if let bell, let frame {
            let placement = frame.picture(bell.placement)
            if !frame.contains(placement.center) { moveBell(to: placement) }
        }
        loadingFrame?.cancel()
        loadingFrame = Task { [weak self, engine, frame] in
            do {
                try await engine?.setFrame(frame)
            } catch {
                if !Task.isCancelled { self?.setFrame(nil) }
            }
        }
    }

    // MARK: - Effects

    #if !LOCKED_CAPTURE
    func turnOn(_ id: String) {
        guard let effect = Effect.library.first(where: { $0.id == id }), look(of: effect) == nil else { return }
        choose(0, of: effect)
    }
    #endif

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
            #if !LOCKED_CAPTURE
            LookTip.turnedOn.sendDonation()
            #endif
        }
        if effect.id == Effect.bell.id {
            if bell == nil { bell = Bell(at: bellTime) }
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

    // MARK: - Camera controls

    var context: CameraIntent.AppContext {
        CameraIntent.AppContext(selfie: position == .front, looks: active.map { .init(id: $0.effect.id, index: $0.look) },
                                amount: tuning.amount, size: tuning.size, depth: tuning.depth, sound: tuning.sound, speed: tuning.speed, frame: frameChoice, isPro: isPro ? true : nil)
    }

    /// A later version may have different effects and looks.
    func restore(_ context: CameraIntent.AppContext) {
        guard !isRecording, phase != .saving else { return }
        #if LOCKED_CAPTURE
        isPro = context.isPro == true
        #endif
        position = context.selfie ? .front : .back
        var restored = EffectTuning()
        if let amount = context.amount, EffectTuning.amounts.contains(amount) { restored.amount = amount }
        if let size = context.size, EffectTuning.sizes.contains(size) { restored.size = size }
        if let depth = context.depth, EffectTuning.depths.contains(depth) { restored.depth = depth }
        if let sound = context.sound, EffectTuning.sounds.contains(sound) { restored.sound = sound }
        if let speed = context.speed, EffectTuning.speeds.contains(speed) { restored.speed = speed }
        if tuning != restored { tuning = restored }
        setFrame(context.frame)
        guard self.context.looks != context.looks else { return }
        var seen = Set<String>()
        active = context.looks.compactMap { look in
            guard let effect = Effect.library.first(where: { $0.id == look.id }),
                  effect.looks.indices.contains(look.index), seen.insert(look.id).inserted else { return nil }
            return (effect, look.index)
        }
        bell = active.contains { $0.effect.id == Effect.bell.id } ? Bell(at: bellTime) : nil
        listenForShakes()
        applyEffects()
    }

    // MARK: - Paid things

    private var paidCaptions: [Int] {
        items.indices.filter { if case let .text(caption) = items[$0].content { !caption.font.isFree } else { false } }
    }

    private var paidStickers: [Sticker] {
        Sticker.library.filter { !$0.isFree && look(of: $0) != nil }
    }

    /// Everything can be tried on the camera, but not recorded.
    private var hasPaidFrame: Bool { PictureFrame.library.contains { !$0.isFree && look(of: $0) != nil } }

    var usesPaid: Bool {
        !isPro && (active.contains { !$0.effect.isFree } || hasPaidFrame || !paidCaptions.isEmpty || !paidStickers.isEmpty)
    }

    func turnOffPaid() {
        for (effect, _) in active where !effect.isFree { toggle(effect) }
        if hasPaidFrame { setFrame(nil) }
        paidStickers.forEach(toggle)
        for index in paidCaptions {
            guard case var .text(caption) = items[index].content else { continue }
            caption.font = CaptionFont.library[0]
            if let image = caption.image() { update(index, with: caption, image: image) }
        }
    }

    /// The mark is a part of the recorded picture, so saving needs no second encoding.
    func applyMark() async {
        try? await engine?.setMark(!isPro)
    }

    // MARK: - Recording

    func startRecording(trace: RecordingTrace = RecordingTrace()) async {
        trace.step("record tap")
        guard let engine, phase == .ready, !starting, !suspended, !isSwitching, !isPreparing else { return }
        guard !usesPaid else {
            asksToTurnOffPaid = true
            return
        }
        let capacity = Task.detached(priority: .userInitiated) {
            let available = Recordings.canStart
            trace.step("storage checked")
            return available
        }
        isPreparing = true
        stopsWhenPrepared = false
        do {
            #if LOCKED_CAPTURE
            let folder = session.sessionContentURL
            #else
            let folder = Recordings.folder
            #endif
            try await engine.startRecording(in: folder, withSound: isSoundOn && hasMicrophone, mark: !isPro, trace: trace) { [weak self] in
                Task { await self?.stopRecording() }
            }
            // Capture the visible effect immediately, including while a new look loads.
            let since = Date.now
            await loading?.value
            await loadingFrame?.value
            trace.step("effects ready")
            guard await capacity.value, !usesPaid else {
                if let url = try? await engine.finishRecording() { try? FileManager.default.removeItem(at: url) }
                if usesPaid { asksToTurnOffPaid = true } else { lostRecording = true }
                isPreparing = false
                return
            }
            phase = .recording(since: since)
            watchSpace()
        } catch {
            lostRecording = true
        }
        isPreparing = false
        if stopsWhenPrepared { await stopRecording() }
    }

    func stopRecording() async {
        if isPreparing {
            stopsWhenPrepared = true
            // The camera must not be stopped before the recording has begun and ended.
            while isPreparing { try? await Task.sleep(for: .milliseconds(10)) }
        }
        if isRecording {
            phase = .saving
            finishing = Task { await finishRecording() }
        }
        // The app may go to the background while the video is being finished.
        await finishing?.value
    }

    private func watchSpace() {
        Task {
            while isRecording {
                try? await Task.sleep(for: .seconds(3))
                if await Task.detached(operation: { Recordings.mustStop }).value { await stopRecording() }
            }
        }
    }

    private func finishRecording() async {
        guard let engine else { return }
        let done = Recordings.stayAwake()
        defer { done.signal() }
        do {
            let url = try await engine.finishRecording()
            motion?.stopAccelerometerUpdates()
            #if LOCKED_CAPTURE
            savedToPhotos = await saveToPhotos(url) == .saved
            if savedToPhotos {
                let saved = url.deletingPathExtension().appendingPathExtension("saved.mp4")
                do {
                    try FileManager.default.moveItem(at: url, to: saved)
                    phase = .result(saved)
                    await engine.stop()
                    return
                } catch {
                    // Keep the original when the file cannot be renamed.
                }
            }
            #endif
            phase = .result(url)
            await engine.stop()
        } catch CameraEngine.Failure.notRecording {
            phase = .ready
        } catch {
            phase = .ready
            lostRecording = true
        }
    }

    #if LOCKED_CAPTURE
    private(set) var savedToPhotos = false
    #else
    func showResult(_ url: URL) async {
        if case let .result(previous) = phase, previous != url { previousResults.append(previous) }
        phase = .result(url)
        await engine?.stop()
    }
    #endif

    func discardResult() async {
        guard case let .result(url) = phase else { return }
        #if LOCKED_CAPTURE
        if savedToPhotos { try? FileManager.default.removeItem(at: url) }
        #else
        try? FileManager.default.removeItem(at: url)
        if let previous = previousResults.popLast() {
            phase = .result(previous)
            return
        }
        Recordings.removeCopies()
        #endif
        phase = .starting
        await start()
    }

    enum Saving {
        case saved, noAccess, failed
    }

    func saveToPhotos(_ url: URL) async -> Saving {
        #if LOCKED_CAPTURE
        guard PHPhotoLibrary.authorizationStatus(for: .addOnly) == .authorized else { return .noAccess }
        #else
        guard await PHPhotoLibrary.requestAuthorization(for: .addOnly) == .authorized else { return .noAccess }
        #endif
        do {
            try await PHPhotoLibrary.shared().performChanges { @Sendable in
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: nil)
            }
            return .saved
        } catch {
            return .failed
        }
    }
}
