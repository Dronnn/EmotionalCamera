//
//  CameraView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

struct CameraView: View {
    @Bindable var model: CameraModel
    @Environment(\.scenePhase) private var scenePhase
    @State private var isAdjusting = false
    @State private var isChoosingSticker = false
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let id = UUID()
        let caption: Caption
        let isNew: Bool
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            if let engine = model.engine {
                CameraPreview(engine: engine)
                    .ignoresSafeArea()
                    .accessibilityHidden(true)
                GestureLayer(begin: model.beginMoving, change: model.move, end: model.endMoving, tap: { point in
                    if !model.isRecording, let caption = model.tap(at: point) { editing = Editing(caption: caption, isNew: false) }
                })
                .ignoresSafeArea()
                LayerFrames(model: model)
                    .opacity(model.isCameraVisible ? 1 : 0)
            }
            switch model.phase {
            case .starting, .saving:
                ProgressView().tint(.ivory)
            case .ready, .recording:
                controls
            case let .result(url):
                ResultView(model: model, url: url)
            case .denied:
                denied
            case .failed:
                ContentUnavailableView("The camera is unavailable", systemImage: "video.slash")
            }
        }
        .overlay {
            if let editing {
                CaptionEditor(caption: editing.caption) { caption in
                    model.set(caption, isNew: editing.isNew)
                    self.editing = nil
                }
            }
        }
        .sheet(isPresented: $isChoosingSticker) { StickerTray(model: model) }
        .statusBarHidden(model.isRecording)
        .onChange(of: scenePhase, initial: true) { _, phase in
            Task {
                switch phase {
                case .active: await model.start()
                case .background: await model.suspend()
                default: break
                }
            }
        }
    }

    private var controls: some View {
        VStack(spacing: 0) {
            if case let .recording(since) = model.phase {
                RecordingTime(since: since)
            } else {
                topBar
            }
            Spacer()
            HStack {
                HStack(spacing: 4) {
                    Button("Stickers", systemImage: "face.smiling") { isChoosingSticker = true }
                    Button("Text", systemImage: "textformat") { editing = Editing(caption: Caption(), isNew: true) }
                }
                .labelStyle(.iconOnly)
                .buttonStyle(GlyphButtonStyle())
                .frame(width: 92)
                .opacity(model.isRecording ? 0 : 1)
                .disabled(model.isRecording)
                Spacer()
                ShutterButton(isRecording: model.isRecording) {
                    Task { await model.startRecording() }
                } stop: {
                    Task { await model.stopRecording() }
                }
                Spacer()
                Button("Adjust effects", systemImage: "slider.horizontal.3") { isAdjusting.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(GlyphButtonStyle())
                    .opacity(model.isRecording ? 0 : 1)
                    .disabled(model.isRecording)
                    .frame(width: 92, alignment: .trailing)
            }
            .padding(.horizontal, 22)

            Group {
                if isAdjusting {
                    TuningPanel(tuning: $model.tuning)
                } else {
                    EffectStrip(model: model)
                }
            }
            .frame(height: isAdjusting ? 160 : 84)
            .opacity(model.isRecording ? 0 : 1)
            .disabled(model.isRecording)
        }
        .background {
            LinearGradient(stops: [.init(color: .clear, location: 0.7), .init(color: .midnight.opacity(0.72), location: 1)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .opacity(model.isRecording ? 0 : 1)
                .allowsHitTesting(false)
        }
        .animation(.easeOut(duration: 0.16), value: model.isRecording)
        .animation(.easeOut(duration: 0.16), value: isAdjusting)
    }

    private var topBar: some View {
        HStack {
            Button(model.isSoundOn ? "Turn sound off" : "Turn sound on", systemImage: model.isSoundOn ? "mic" : "mic.slash") {
                model.isSoundOn.toggle()
            }
            Spacer()
            if CameraEngine.supportsWindow {
                Button(model.isWindowOn ? "Close second camera" : "Open second camera", systemImage: model.isWindowOn ? "pip.remove" : "pip") {
                    Task { await model.toggleWindow() }
                }
            }
            Button("Switch camera", systemImage: "arrow.triangle.2.circlepath.camera") {
                Task { await model.flip() }
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(GlyphButtonStyle())
        .padding(.horizontal, 18)
    }

    private var denied: some View {
        ContentUnavailableView {
            Label("Camera access is off", systemImage: "video.slash")
        } description: {
            Text("Allow access in Settings to record a video message.")
        } actions: {
            Link("Open Settings", destination: URL(string: UIApplication.openSettingsURLString)!)
                .buttonStyle(.borderedProminent)
                .tint(.blush)
        }
    }
}

private struct TuningPanel: View {
    @Binding var tuning: EffectTuning

    var body: some View {
        VStack(spacing: 0) {
            row("Amount", value: $tuning.amount, in: EffectTuning.amounts, low: "circle", high: "circle.grid.3x3")
            row("Size", value: $tuning.size, in: EffectTuning.sizes, low: "minus", high: "plus")
            row("Depth", value: $tuning.depth, in: EffectTuning.depths, low: "person.fill", high: "person")
            row("Sound", value: $tuning.sound, in: EffectTuning.sounds, low: "speaker.slash", high: "speaker.wave.2")
        }
        .padding(.horizontal, 24)
    }

    private func row(_ title: LocalizedStringResource, value: Binding<Float>, in range: ClosedRange<Float>, low: String, high: String) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 62, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: value, in: range) {
                Text(title)
            } minimumValueLabel: {
                Image(systemName: low)
            } maximumValueLabel: {
                Image(systemName: high)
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
                    if isRecording, let pressed, pressed.timeIntervalSinceNow < -0.4 { stop() }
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

#Preview {
    CameraView(model: CameraModel())
}
