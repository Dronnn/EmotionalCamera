//
//  Controls.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AppIntents
import SwiftUI
import WidgetKit

@main
struct Controls: WidgetBundle {
    var body: some Widget {
        Film()
        Selfie()
    }
}

private struct Film: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.mrmaier.EmotionalCamera.Film") {
            ControlWidgetButton(action: CameraIntent(selfie: false)) {
                Label("Film", systemImage: "video.fill")
            }
            .tint(.blush)
        }
        .displayName("Film")
    }
}

private struct Selfie: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.mrmaier.EmotionalCamera.Selfie") {
            ControlWidgetButton(action: CameraIntent(selfie: true)) {
                Label("Selfie", systemImage: "person.crop.rectangle.fill")
            }
            .tint(.blush)
        }
        .displayName("Selfie")
    }
}
