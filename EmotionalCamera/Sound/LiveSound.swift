//
//  LiveSound.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Plays the sound of the effects together with the picture on the screen, before and during a recording.
actor LiveSound {
    /// The screen shows a frame this much later than the camera took it, in seconds.
    private static let screenDelay = 0.07
    private static let step = 0.1, ahead = 0.3
    private static var now: Double { CMClockGetTime(CMClockGetHostTimeClock()).seconds }

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundBank.rate, channels: 1)!
    private var soundtrack = Soundtrack()
    private var tuning = EffectTuning()
    private var task: Task<Void, Never>?
    /// Host time up to which the sound is scheduled.
    private var end = 0.0

    /// New effects and a new volume are heard after a moment, without a break in the sound.
    /// - Parameter start: host time of the first frame, the zero of the effects' time.
    func play(_ soundtrack: Soundtrack, since start: Double, tuning: EffectTuning) {
        self.soundtrack = soundtrack
        self.tuning = tuning
        guard !soundtrack.isEmpty, tuning.sound > 0 else {
            stop()
            return
        }
        guard task == nil else { return }
        task = Task {
            while !Task.isCancelled {
                // Also after a call or a change of headphones, when the system stops the output.
                if !engine.isRunning { try? startOutput() }
                while engine.isRunning, end < Self.now + Self.ahead {
                    if let buffer = Self.buffer(self.soundtrack, at: end - start - Self.screenDelay, tuning: self.tuning, format: format) {
                        player.scheduleBuffer(buffer, completionHandler: nil)
                    }
                    end += Self.step
                }
                try? await Task.sleep(for: .seconds(Self.step))
            }
        }
    }

    private func startOutput() throws {
        if player.engine == nil { engine.attach(player) }
        player.stop()
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()
        end = Self.now + Self.step
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: end)))
    }

    func stop() {
        task?.cancel()
        task = nil
        guard engine.isRunning else { return }
        player.stop()
        engine.stop()
    }

    static func buffer(_ soundtrack: Soundtrack, at time: Double, tuning: EffectTuning, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        var samples = [Float](repeating: 0, count: Int(step * format.sampleRate))
        soundtrack.add(to: &samples, at: time, rate: format.sampleRate, tuning: tuning)
        Soundtrack.limit(&samples)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)), let channel = buffer.floatChannelData?[0] else { return nil }
        buffer.frameLength = buffer.frameCapacity
        channel.update(from: samples, count: samples.count)
        return buffer
    }
}
