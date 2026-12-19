//
//  ResultView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVKit
import Photos
import StoreKit
import SwiftUI

/// Plays the finished clip. From here it can be saved, shared or recorded again.
struct ResultView: View {
    let model: CameraModel
    let area: PictureArea
    @Environment(\.requestReview) private var requestReview
    @State private var export: ExportModel
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var time = 0.0
    @State private var isSaved = false
    /// The whole video is in Photos, not only a part of it.
    @State private var isKept = false
    @State private var showsSaved = false
    @State private var problem: Problem?
    @State private var isConfirming = false
    @State private var explainsPhotos = false
    @State private var knowsAboutPhotos = false
    /// The explanation waits until the settings have closed.
    @State private var saysWhy = false
    /// Photos is still copying the file.
    @State private var isSaving = false
    @State private var isAdjusting = false
    @State private var shared: SharedFile?

    private enum Problem: Identifiable {
        case noAccess, failed
        var id: Self { self }
    }

    private struct SharedFile: Identifiable {
        let url: URL
        var id: URL { url }
    }

    init(model: CameraModel, url: URL, area: PictureArea) {
        self.model = model
        self.area = area
        let isSaved = url.lastPathComponent.hasSuffix(".saved.mp4") || url.isSavedVideo
        _isSaved = State(initialValue: isSaved)
        _isKept = State(initialValue: isSaved)
        _export = State(initialValue: ExportModel(source: url))
    }

    var body: some View {
        ZStack(alignment: .top) {
            PlayerView(player: player)
                .accessibilityHidden(true)
                .overlay(alignment: .bottom) { progressBar }
                .clipShape(.rect(cornerRadius: area.cornerRadius))
                .placed(in: area)
            if !model.isPro {
                WatermarkButton(window: PictureFrame.window(of: export.source), title: "Get Pro") { model.showsPro = true }
                    .placed(in: area)
            }
            VStack(spacing: 14) {
                topBar
                if showsSaved {
                    Text("Saved to Photos")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.ivory)
                        .padding(.horizontal, 26)
                        .frame(height: 40)
                        .background(Color.midnight.opacity(0.85), in: .capsule)
                        .transition(.opacity)
                }
            }
            .padding(.top, max(area.frame.minY, area.insets.top) + 11)
            .padding(.leading, area.insets.leading)
            .padding(.trailing, area.insets.trailing)
            VStack {
                Spacer()
                buttons.padding(.bottom, max(area.insets.bottom - 4, 12))
            }
            .padding(.leading, area.insets.leading)
            .padding(.trailing, area.insets.trailing)
            if export.progress != nil, !isAdjusting { ExportProgress(export: export) }
        }
        .ignoresSafeArea()
        .animation(.easeOut(duration: 0.2), value: showsSaved)
        .sheet(isPresented: $isAdjusting, onDismiss: { if saysWhy { explainsPhotos = true } }) {
            ExportSheet(export: export, save: save, share: share)
        }
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .alert("The video is not saved", isPresented: Binding { problem != nil && !isAdjusting } set: { if !$0 { problem = nil } }, presenting: problem) { problem in
            if problem == .noAccess {
                Button("Open Settings") { UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!) }
            }
            Button("OK", role: .cancel) {}
        } message: { problem in
            switch problem {
            case .noAccess: Text("Allow adding to Photos in Settings, or send the video with Share.")
            case .failed: Text("Check the free space on your iPhone and try again.")
            }
        }
        .task {
            await export.load()
            guard !Task.isCancelled else { return }
            play()
            await model.pro.load()
        }
        .task(id: export.settings.trim) {
            while !Task.isCancelled {
                time = player.currentTime().seconds
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        .onChange(of: export.settings) { old, new in
            isSaved = false
            export.removeCopy()
            if old.trim != new.trim, !export.isTrimming { play() }
        }
        .onChange(of: export.isTrimming) { _, isTrimming in
            if !isTrimming { play() }
        }
        .sheet(isPresented: $explainsPhotos, onDismiss: { saysWhy = false; save() }) { PhotosAccessView() }
        .onDisappear {
            player.pause()
            export.removeCopy()
        }
    }

    private func play() {
        looper?.disableLooping()
        player.removeAllItems()
        let item = AVPlayerItem(url: export.source)
        if let trim = export.settings.trim {
            let range = CMTimeRange(start: CMTime(seconds: trim.lowerBound, preferredTimescale: 600), end: CMTime(seconds: trim.upperBound, preferredTimescale: 600))
            looper = AVPlayerLooper(player: player, templateItem: item, timeRange: range)
        } else {
            looper = AVPlayerLooper(player: player, templateItem: item)
        }
        player.play()
    }

    private var topBar: some View {
        HStack {
            Button("Retake", systemImage: "xmark") {
                if isKept { Task { await model.discardResult() } } else { isConfirming = true }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(GlyphButtonStyle())
            .confirmationDialog("Discard this video?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { Task { await model.discardResult() } }
            }
            Spacer()
            if !model.isPro {
                Button { model.showsPro = true } label: {
                    if let price = model.pro.price { Text("Get Pro · \(price)") } else { Text("Get Pro") }
                }
                .buttonStyle(CapsuleGlyphStyle())
                .accessibilityIdentifier("removeMark")
            }
            Button("Export", systemImage: "slider.horizontal.3") { isAdjusting = true }
                .buttonStyle(CapsuleGlyphStyle())
        }
        .disabled(isSaving)
        .padding(.horizontal, 14)
    }

    private var progressBar: some View {
        let start = export.settings.trim?.lowerBound ?? 0, end = export.settings.trim?.upperBound ?? export.duration
        let share = end > start ? min(1, max(0, (time - start) / (end - start))) : 0
        return VStack(spacing: 8) {
            HStack {
                Text(max(0, time - start).clock)
                Spacer()
                Text((end - start).clock)
            }
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            Capsule().fill(Color.ivory.opacity(0.35))
                .overlay(alignment: .leading) {
                    GeometryReader { Capsule().fill(Color.ivory).frame(width: $0.size.width * share) }
                }
                .frame(height: 4)
        }
        .foregroundStyle(Color.ivory)
        .shadow(color: .black.opacity(0.5), radius: 3)
        .padding(.horizontal, 20)
        .padding(.bottom, max(22, 90 - area.roomBelow))
        .accessibilityHidden(true)
    }

    private var buttons: some View {
        HStack(spacing: 14) {
            Button(isSaved ? "Saved" : "Save", systemImage: isSaved ? "checkmark" : "square.and.arrow.down", action: save)
                .buttonStyle(WideButtonStyle(isMain: false))
                .disabled(isSaved)
            Button("Share", systemImage: "square.and.arrow.up", action: share)
                .buttonStyle(WideButtonStyle(isMain: true))
        }
        .disabled(export.progress != nil || isSaving)
        .padding(.horizontal, 20)
    }

    private func save() {
        // The system asks only once: say first why.
        if !knowsAboutPhotos, PHPhotoLibrary.authorizationStatus(for: .addOnly) == .notDetermined {
            knowsAboutPhotos = true
            if isAdjusting { (saysWhy, isAdjusting) = (true, false) } else { explainsPhotos = true }
            return
        }
        isSaving = true
        Task {
            defer { isSaving = false }
            do {
                let isWhole = export.settings.trim == nil
                let url = try await export.file()
                isAdjusting = false
                let outcome = await model.saveToPhotos(url)
                isSaving = false
                switch outcome {
                case .saved:
                    (isSaved, showsSaved) = (true, true)
                    if isWhole {
                        isKept = true
                        export.source.markAsSaved()
                    }
                    let review = ReviewRequest()
                    review.saved()
                    try? await Task.sleep(for: .seconds(2))
                    showsSaved = false
                    #if targetEnvironment(simulator)
                    guard ProcessInfo.processInfo.environment["SKIP_INTRO"] != "1" else { return }
                    #endif
                    // Never over the camera or another window. Then the next save asks.
                    guard review.isTime, UIApplication.shared.applicationState == .active,
                          case .result(export.source) = model.phase, shared == nil, !isAdjusting, !model.showsPro, !explainsPhotos else { return }
                    requestReview()
                    review.requested()
                case .noAccess: problem = .noAccess
                case .failed: problem = .failed
                }
            } catch is CancellationError {
            } catch {
                isAdjusting = false
                problem = .failed
            }
        }
    }

    private func share() {
        Task {
            do {
                let url = try await export.file()
                if isAdjusting {
                    isAdjusting = false
                    // One sheet has to go before the next one can come.
                    try await Task.sleep(for: .milliseconds(500))
                }
                shared = SharedFile(url: url)
            } catch is CancellationError {
            } catch {
                isAdjusting = false
                problem = .failed
            }
        }
    }
}

extension Double {
    /// Seconds as 0:05.
    var clock: String { Duration.seconds(self).formatted(.time(pattern: .minuteSecond)) }
}

struct ExportProgress: View {
    let export: ExportModel

    var body: some View {
        ZStack {
            Color.black.opacity(0.55)
            VStack(spacing: 18) {
                Text("Preparing the video").font(.system(size: 17, weight: .semibold))
                ProgressView(value: export.progress ?? 0).tint(.blush)
                Text(export.progress ?? 0, format: .percent.precision(.fractionLength(0)))
                    .font(.system(size: 15).monospacedDigit())
                Button("Cancel") { export.removeCopy() }
                    .font(.system(size: 17, weight: .medium))
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Color.ivory)
            .padding(24)
            .frame(width: 280)
            .background(Color.midnight, in: .rect(cornerRadius: 28))
        }
        .ignoresSafeArea()
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
