//
//  LockedCapture.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import ExtensionKit
import Foundation
import LockedCameraCapture
import SwiftUI

@main
struct LockedCapture: @MainActor LockedCameraCaptureExtension {
    var body: some LockedCameraCaptureExtensionScene {
        LockedCameraCaptureUIScene { session in
            Viewfinder(session: session)
        }
    }
}

private struct Viewfinder: View {
    @State private var model: CameraModel

    init(session: LockedCameraCaptureSession) {
        _model = State(initialValue: CameraModel(session: session))
    }

    var body: some View {
        CameraView(model: model)
            .preferredColorScheme(.dark)
    }
}

struct UnlockCameraView: View {
    let session: LockedCameraCaptureSession

    var body: some View {
        Button("Unlock to allow camera access") {
            Task { try? await session.openApplication(for: NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)) }
        }
        .buttonStyle(WideButtonStyle(isMain: true))
        .padding(.horizontal, 20)
    }
}

struct LockedResultView: View {
    let model: CameraModel
    let url: URL
    let area: PictureArea
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var failed = false

    var body: some View {
        ZStack {
            PlayerView(player: player)
                .accessibilityHidden(true)
                .overlay { if !model.isPro { WatermarkView(window: PictureFrame.window(of: url)) } }
                .clipShape(.rect(cornerRadius: area.cornerRadius))
                .placed(in: area)
                .ignoresSafeArea()
            VStack {
                Text(model.savedToPhotos ? "Saved to Photos" : "Saved on iPhone")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Color.ivory)
                    .padding(.horizontal, 26)
                    .frame(height: 40)
                    .background(Color.midnight.opacity(0.85), in: .capsule)
                Spacer()
                Button("New video") { Task { await model.discardResult() } }
                    .buttonStyle(WideButtonStyle(isMain: false))
                Button("Unlock to share") { Task { await unlock() } }
                    .buttonStyle(WideButtonStyle(isMain: true))
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
        }
        .onAppear {
            looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
            player.play()
        }
        .onDisappear { player.pause() }
        .alert("Couldn’t open the video", isPresented: $failed) {
            Button("OK", role: .cancel) {}
        }
    }

    private func unlock() async {
        let activity = NSUserActivity(activityType: NSUserActivityTypeLockedCameraCapture)
        activity.userInfo = ["video": url.lastPathComponent]
        do {
            try await model.session.openApplication(for: activity)
        } catch LockedCameraCaptureSession.ApplicationLaunchError.authenticationFailed {
            return
        } catch {
            failed = true
        }
    }
}
