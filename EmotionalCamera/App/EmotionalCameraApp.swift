//
//  EmotionalCameraApp.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

@main
struct EmotionalCameraApp: App {
    @State private var model = CameraModel()

    var body: some Scene {
        WindowGroup {
            CameraView(model: model)
                .preferredColorScheme(.dark)
        }
    }
}
