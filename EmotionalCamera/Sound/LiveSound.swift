//
//  LiveSound.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Plays the sound of the effects while a video is being recorded, together with the picture on the screen.
actor LiveSound {
    /// The screen shows a frame this much later than the camera took it, in seconds.
    private static let screenDelay = 0.07
    private static let step = 0.1, ahead = 0.3

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundBank.rate, channels: 1)!
    private var task: Task<Void, Never>?

    /// - Parameter start: host time of the first frame, the zero of the effects' time.
    func play(_ soundtrack: Soundtrack, since start: Double, tuning: EffectTuning) throws {
        stop()
        guard !soundtrack.isEmpty, tuning.sound > 0 else { return }
        if player.engine == nil { engine.attach(player) }
        // The output may have changed since the last recording.
        engine.connect(player, to: engine.mainMixerNode, format: format)
        try engine.start()

        let first = CMClockGetTime(CMClockGetHostTimeClock()).seconds + 0.1
        var time = first
        func addNext() {
            guard let buffer = Self.buffer(soundtrack, at: time - start - Self.screenDelay, tuning: tuning, format: format) else { return }
            player.scheduleBuffer(buffer, completionHandler: nil)
            time += Self.step
        }
        addNext()
        player.play(at: AVAudioTime(hostTime: AVAudioTime.hostTime(forSeconds: first)))
        task = Task {
            while !Task.isCancelled {
                while time < CMClockGetTime(CMClockGetHostTimeClock()).seconds + Self.ahead { addNext() }
                try? await Task.sleep(for: .seconds(Self.step))
            }
        }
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
