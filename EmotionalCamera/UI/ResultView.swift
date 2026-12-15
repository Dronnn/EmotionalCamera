//
//  ResultView.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVKit
import SwiftUI

/// Plays the finished clip. From here it can be saved, shared or recorded again.
struct ResultView: View {
    let model: CameraModel
    let url: URL
    @State private var player = AVQueuePlayer()
    @State private var looper: AVPlayerLooper?
    @State private var saved: Bool?
    @State private var isConfirming = false

    var body: some View {
        PlayerView(player: player)
            .ignoresSafeArea()
            .overlay(alignment: .bottom) { actions }
            .onAppear {
                try? AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothHFP])
                looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
                player.play()
            }
            .onDisappear { player.pause() }
    }

    private var actions: some View {
        HStack {
            Button("Retake", systemImage: "arrow.counterclockwise") {
                if saved == true { Task { await model.discardResult() } } else { isConfirming = true }
            }
            .confirmationDialog("Discard this video?", isPresented: $isConfirming, titleVisibility: .visible) {
                Button("Discard", role: .destructive) { Task { await model.discardResult() } }
            }
            Spacer()
            Button(saved == true ? "Saved" : "Save", systemImage: saved == true ? "checkmark" : "square.and.arrow.down") {
                Task { saved = await model.saveToPhotos(url) }
            }
            .disabled(saved == true)
            Spacer()
            ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(Color.ivory)
        .padding(.horizontal, 28)
        .padding(.vertical, 18)
        .background(.black.opacity(0.45), in: .capsule)
        .padding(.horizontal, 16)
        .alert("The video was not saved", isPresented: Binding { saved == false } set: { _ in saved = nil }) {
        } message: {
            Text("Allow adding to Photos in Settings and try again.")
        }
    }
}

private struct PlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .black
        let layer = view.layer as! AVPlayerLayer
        layer.player = player
        layer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: LayerView, context: Context) {}

    final class LayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
    }
}
