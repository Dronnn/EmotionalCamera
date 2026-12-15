//
//  SoundSession.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// The audio session of the app: the microphone and the loudspeaker work at the same time.
nonisolated enum SoundSession {
    /// The effects must not come back through the microphone. Newer iPhones remove the sound
    /// of their own loudspeaker from the recording.
    static func prepare() throws {
        let session = AVAudioSession.sharedInstance()
        // Headphones are for listening only: their microphones sound worse than the one of the iPhone.
        try session.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        if #available(iOS 18.2, *), session.isEchoCancelledInputAvailable { try session.setPrefersEchoCancelledInput(true) }
        try session.setActive(true)
    }

    /// The microphone hears the effects from the loudspeaker, so they are in the recording already.
    static var microphoneHearsEffects: Bool {
        let session = AVAudioSession.sharedInstance()
        if #available(iOS 18.2, *), session.isEchoCancelledInputEnabled { return false }
        return session.currentRoute.outputs.contains { $0.portType == .builtInSpeaker }
    }
}
