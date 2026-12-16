//
//  CameraView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AppIntents
import AVKit
import Combine
import Foundation
import SwiftUI

struct CameraView: View {
    @Bindable var model: CameraModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAdjusting = false
    @State private var isChoosingSticker = false
    @State private var showsFrames = false
    @State private var editing: Editing?
    #if !targetEnvironment(simulator)
    @State private var contextUpdate: Task<Void, Never>?
    #endif
    #if !LOCKED_CAPTURE
    @State private var showsNews = false
    @State private var checkedNews = false
    @State private var pendingNews: NewsCard.Action?
    #endif

    private struct Editing: Identifiable {
        let id = UUID()
        let caption: Caption
        let isNew: Bool
    }

    var body: some View {
        GeometryReader { proxy in
            content(in: PictureArea(safeSize: proxy.size, insets: proxy.safeAreaInsets))
        }
        .background(.black)
        // The keyboard covers the picture instead of squeezing it.
        .ignoresSafeArea(.keyboard)
        .overlay {
            if let editing {
                CaptionEditor(caption: editing.caption, isPro: model.isPro) { caption in
                    model.set(caption, isNew: editing.isNew)
                    self.editing = nil
                }
            }
        }
        .sheet(isPresented: $isChoosingSticker) { StickerTray(model: model, showsFrames: showsFrames) }
        .statusBarHidden(model.isRecording)
        .alert("Turn off paid effects to record", isPresented: $model.asksToTurnOffPaid) {
            #if !LOCKED_CAPTURE
            Button("Get Pro") { model.showsPro = true }
            #endif
            Button("Turn off") { model.turnOffPaid() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Everything with a lock can be tried, but not recorded in the free version.")
        }
        .alert("The video is not saved", isPresented: $model.lostRecording) {} message: {
            Text("Check the free space on your iPhone and try again.")
        }
        #if !LOCKED_CAPTURE
        .sheet(isPresented: $model.showsPro) { ProView(pro: model.pro) }
        .onChange(of: model.phase) { _, phase in
            guard phase == .ready else {
                showsNews = false
                return
            }
            guard !checkedNews else { return }
            checkedNews = true
            showsNews = !model.launch.news.isEmpty
            model.launch.remember()
        }
        .sheet(isPresented: $showsNews, onDismiss: openNews) {
            WhatsNewView(launch: model.launch) { pendingNews = $0 }
        }
        #endif
        .onCameraCaptureEvent(isEnabled: canRecord) { event in
            guard event.phase == .ended else { return }
            let trace = RecordingTrace()
            Task {
                if model.isRecording { await model.stopRecording() } else { await model.startRecording(trace: trace) }
            }
        }
        #if !targetEnvironment(simulator)
        .onReceive(NotificationCenter.default.publisher(for: CameraIntent.requested)) { request in
            guard let selfie = request.object as? Bool else { return }
            Task { await model.openCamera(selfie: selfie) }
        }
        .onChange(of: model.context) { old, context in
            contextUpdate?.cancel()
            contextUpdate = Task {
                // A drag on a slider only needs one update.
                if old.selfie == context.selfie, old.looks == context.looks, old.frame == context.frame {
                    try? await Task.sleep(for: .milliseconds(150))
                }
                guard !Task.isCancelled else { return }
                try? await CameraIntent.updateAppContext(context)
            }
        }
        #endif
        .onChange(of: model.isPro, initial: true) { Task { await model.applyMark() } }
        .onChange(of: scenePhase, initial: true) { _, phase in
            Task {
                switch phase {
                case .active:
                    #if !targetEnvironment(simulator)
                    let context = try? await CameraIntent.appContext
                    if let context { model.restore(context) }
                    #if !LOCKED_CAPTURE
                    // The camera on the Lock Screen knows about Pro only from here.
                    if context != model.context { try? await CameraIntent.updateAppContext(model.context) }
                    #endif
                    #endif
                    guard scenePhase == .active else { return }
                    await model.welcomeOrStart()
                case .background: await model.suspend()
                default: break
                }
            }
        }
    }

    private var canRecord: Bool {
        #if !LOCKED_CAPTURE
        if showsNews || model.showsPro { return false }
        #endif
        return model.isCameraVisible && editing == nil && !isChoosingSticker && !model.asksToTurnOffPaid
    }

    #if !LOCKED_CAPTURE
    private func openNews() {
        guard let action = pendingNews else { return }
        pendingNews = nil
        switch action {
        case let .effect(id):
            model.turnOn(id)
        case .stickers:
            showsFrames = false
            isChoosingSticker = true
        case .frames:
            showsFrames = true
            isChoosingSticker = true
        case .caption:
            editing = Editing(caption: Caption(), isNew: true)
        case .window:
            Task { if !model.isWindowOn { await model.toggleWindow() } }
        }
    }
    #endif

    private func content(in area: PictureArea) -> some View {
        ZStack {
            if let engine = model.engine {
                Group {
                    ZStack {
                        CameraPreview(engine: engine)
                            // Keep the Metal layer visible to the display link during warm-up.
                            .overlay { if !model.isCameraVisible && model.phase != .saving { Color.black } }
                            .animation(.easeOut(duration: 0.3), value: model.isCameraVisible)
                        if let cover = model.cover {
                            Image(decorative: cover, scale: 1)
                                .resizable()
                                .blur(radius: 24, opaque: true)
                                .transition(.opacity)
                        }
                    }
                    .accessibilityHidden(true)
                    .clipShape(.rect(cornerRadius: area.cornerRadius))
                    .placed(in: area)
                    GestureLayer(begin: model.beginMoving, change: model.move, end: model.endMoving, tap: { point in
                        if let caption = model.tap(at: point) { editing = Editing(caption: caption, isNew: false) }
                    })
                    .placed(in: area)
                    LayerFrames(model: model)
                        .placed(in: area)
                        .opacity(model.isCameraVisible && editing == nil ? 1 : 0)
                    #if !LOCKED_CAPTURE
                    if !model.isPro, model.isCameraVisible, editing == nil {
                        WatermarkButton(window: model.frame?.window, title: "Remove watermark") { model.showsPro = true }
                            .placed(in: area)
                    }
                    #endif
                }
                .ignoresSafeArea()
            }
            switch model.phase {
            #if !LOCKED_CAPTURE
            case .welcome:
                if model.launch.isFirst {
                    OnboardingView { Task { await model.start() } }
                        .onAppear { model.launch.remember() }
                } else {
                    WelcomeView { Task { await model.start() } }
                }
            #endif
            case .starting, .saving:
                ProgressView().tint(.ivory)
            case .ready, .recording:
                controls(in: area).opacity(editing == nil ? 1 : 0)
            case let .result(url):
                #if LOCKED_CAPTURE
                LockedResultView(model: model, url: url, area: area)
                #else
                ResultView(model: model, url: url, area: area).id(url)
                #endif
            case .denied:
                #if LOCKED_CAPTURE
                UnlockCameraView(session: model.session)
                #else
                CameraOffView()
                #endif
            case .failed:
                ContentUnavailableView {
                    Label("The camera is unavailable", systemImage: "video.slash")
                } actions: {
                    Button("Try again") { Task { await model.start() } }
                }
            }
        }
    }

    private func controls(in area: PictureArea) -> some View {
        VStack(spacing: 0) {
            Group {
                if case let .recording(since) = model.phase {
                    RecordingTime(since: since)
                } else {
                    topBar
                }
            }
            .padding(.top, max(0, area.frame.minY - area.insets.top) + 11)
            if !model.hasMicrophone, model.isSoundOn, !model.isRecording {
                SilentNote().padding(.horizontal, 20).padding(.top, 8)
            }
            Spacer()
            HStack {
                HStack(spacing: 10) {
                    Button("Stickers", systemImage: "face.smiling") {
                        showsFrames = false
                        isChoosingSticker = true
                    }
                    Button("Text", systemImage: "textformat") { editing = Editing(caption: Caption(), isNew: true) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(GlyphButtonStyle())
                .frame(width: 98)
                .opacity(model.isRecording ? 0 : 1)
                .disabled(model.isRecording)
                Spacer()
                ShutterButton(isRecording: model.isRecording) {
                    let trace = RecordingTrace()
                    Task { await model.startRecording(trace: trace) }
                } stop: {
                    Task { await model.stopRecording() }
                }
                Spacer()
                HStack(spacing: 10) {
                    if !model.isRecording {
                        Button("Switch camera", systemImage: "arrow.triangle.2.circlepath.camera") {
                            Task { await model.flip() }
                        }
                        Button("Adjust effects", systemImage: "slider.horizontal.3") { isAdjusting.toggle() }
                    }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(GlyphButtonStyle())
                .frame(width: 98, height: 44)
            }
            .padding(.horizontal, 18)
            // The shutter stands on the picture, the effects below it when there is room.
            .padding(.bottom, isAdjusting ? 8 : max(0, area.roomBelow - 70) + 16)

            Group {
                if isAdjusting {
                    TuningPanel(tuning: $model.tuning)
                } else {
                    EffectStrip(model: model)
                }
            }
            .frame(height: isAdjusting ? 156 : 70)
            .opacity(model.isRecording ? 0 : 1)
            .disabled(model.isRecording)
        }
        .background(alignment: .bottom) {
            LinearGradient(colors: [.clear, .midnight.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                .frame(height: 330)
                .ignoresSafeArea()
                .opacity(isAdjusting && !model.isRecording ? 1 : 0)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.16), value: model.isRecording)
        .animation(.easeOut(duration: 0.16), value: isAdjusting)
    }

    private var topBar: some View {
        HStack {
            Button(model.isSoundOn ? "Turn sound off" : "Turn sound on", systemImage: model.isSoundOn && model.hasMicrophone ? "mic" : "mic.slash") {
                model.isSoundOn.toggle()
            }
            Button {
                Task { await model.toggleResolution() }
            } label: {
                Text(verbatim: model.resolution == .ultraHD ? "4K" : "HD")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(model.resolution == .ultraHD ? Color.blush : .ivory)
                    .opacity(model.canRecordUltraHD ? 1 : 0.45)
            }
            .disabled(!model.canRecordUltraHD)
            .accessibilityLabel(Text("Resolution"))
            .accessibilityValue(Text(verbatim: model.resolution == .ultraHD ? "4K" : "HD"))
            .accessibilityHint(model.isWindowOn ? Text("4K works with one camera only") : Text(verbatim: ""))
            Spacer()
            if CameraEngine.supportsWindow {
                Button(model.isWindowOn ? "Close second camera" : "Open second camera", systemImage: model.isWindowOn ? "pip.remove" : "pip") {
                    Task { await model.toggleWindow() }
                }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle())
        .padding(.horizontal, 14)
    }
}

private struct TuningPanel: View {
    @Binding var tuning: EffectTuning

    var body: some View {
        VStack(spacing: 0) {
            row("Amount", value: $tuning.amount, in: EffectTuning.amounts, low: icon("circle"), high: icon("circle.grid.3x3"))
            row("Size", value: $tuning.size, in: EffectTuning.sizes, low: icon("minus"), high: icon("plus"))
            row("Depth", value: $tuning.depth, in: EffectTuning.depths, low: Text("Behind"), high: Text("In front"))
            row("Speed", value: $tuning.speed, in: EffectTuning.speeds, low: icon("tortoise"), high: icon("hare"))
            row("Sound", value: $tuning.sound, in: EffectTuning.sounds, low: icon("speaker.slash"), high: icon("speaker.wave.2"))
        }
        .padding(.horizontal, 24)
    }

    private func icon(_ name: String) -> Text { Text(Image(systemName: name)) }

    private func row(_ title: LocalizedStringResource, value: Binding<Float>, in range: ClosedRange<Float>, low: Text, high: Text) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 62, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: value, in: range) {
                Text(title)
            } minimumValueLabel: {
                low
            } maximumValueLabel: {
                high
            }
            .font(.system(size: 13))
            .tint(.blush)
        }
        .foregroundStyle(Color.ivory)
        .frame(height: 38)
    }
}

private struct RecordingTime: View {
    let since: Date

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color.capture).frame(width: 8, height: 8)
            Text(since, style: .timer)
                .font(.system(size: 16, weight: .semibold).monospacedDigit())
                .foregroundStyle(Color.ivory)
        }
        .frame(minWidth: 96, minHeight: 34)
        .background(.black.opacity(0.5), in: .capsule)
        .frame(height: 44)
        .accessibilityElement(children: .combine)
    }
}

/// Touch down starts recording. A tap leaves it running until the next tap, a hold stops it on release.
private struct ShutterButton: View {
    let isRecording: Bool
    let start: () -> Void
    let stop: () -> Void
    @State private var pressed: Date?

    var body: some View {
        ZStack {
            Circle().fill(.black.opacity(0.35))
            Circle().strokeBorder(Color.ivory, lineWidth: 3)
            RoundedRectangle(cornerRadius: isRecording ? 6 : 30)
                .fill(Color.capture)
                .frame(width: isRecording ? 28 : 60, height: isRecording ? 28 : 60)
        }
        .frame(width: 76, height: 76)
        .contentShape(.circle)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard pressed == nil else { return }
                    pressed = .now
                    if isRecording { stop() } else { start() }
                }
                .onEnded { _ in
                    if let pressed, pressed.timeIntervalSinceNow < -0.4 { stop() }
                    pressed = nil
                }
        )
        .sensoryFeedback(.impact, trigger: isRecording)
        .accessibilityElement()
        .accessibilityLabel(isRecording ? Text("Stop recording") : Text("Record"))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { isRecording ? stop() : start() }
    }
}

#if !LOCKED_CAPTURE
#Preview {
    CameraView(model: CameraModel())
}
#endif
