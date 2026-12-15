//
//  SoundtrackTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Testing
@testable import EmotionalCamera

struct SoundtrackTests {
    private let rate = SoundBank.rate

    private func sound(_ emitters: [Emitter], at time: Double, seconds: Double, tuning: EffectTuning = .init(amount: 1, sound: 1)) -> [Float] {
        var samples = [Float](repeating: 0, count: Int(seconds * rate))
        Soundtrack(emitters).add(to: &samples, at: time, rate: rate, tuning: tuning)
        return samples
    }

    private func loudness(_ samples: some Collection<Float>) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
    }

    @Test(arguments: Effect.library)
    func everyEffectIsHeardInEveryLook(effect: Effect) {
        for look in effect.looks { #expect(loudness(sound(look.emitters, at: 0, seconds: 6)) > 0.001) }
    }

    /// The writer gets the sound in short pieces. Together they must be the same as one long piece.
    @Test func piecesJoinWithoutSeams() {
        let emitters = Effect.library.flatMap { $0.looks[0].emitters }
        let whole = sound(emitters, at: 3, seconds: 1.024)
        let pieces = (0..<48).flatMap { sound(emitters, at: 3 + Double($0 * 1024) / rate, seconds: 1024 / rate) }
        #expect(zip(whole, pieces).allSatisfy { abs($0 - $1) < 0.02 })
    }

    /// A burst is heard in the frame where it is seen.
    @Test func boomComesWithTheFlash() throws {
        let emitter = Emitter(mechanic: .show([.peony]), seed: 5, depth: 0.1...0.1, size: 1...1)
        let shell = try #require(FireworkShow(kinds: [.peony], seed: 5).launches(in: 0..<0.1, tuning: .init(amount: 1)).first)
        let burst = shell.launch + Double(shell.rise)
        let before = sound([emitter], at: burst - 0.03, seconds: 0.028), after = sound([emitter], at: burst, seconds: 0.03)
        #expect(loudness(after) > 4 * loudness(before))
    }

    @Test func sliderAtZeroIsSilence() {
        #expect(sound([Emitter(mechanic: .show([.peony]), seed: 5, depth: 0.1...0.1, size: 1...1)], at: 0, seconds: 2, tuning: .init(amount: 1, sound: 0)).allSatisfy { $0 == 0 })
    }

    /// What is played during the recording is what is written to the video.
    @Test func liveSoundIsTheRecordedSound() throws {
        let emitters = [Emitter(mechanic: .show([.peony]), seed: 5, depth: 0.1...0.1, size: 1...1)]
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let tuning = EffectTuning(amount: 1, sound: 0.6)
        for time in stride(from: 1.0, to: 4, by: 0.5) {
            let buffer = try #require(LiveSound.buffer(Soundtrack(emitters), at: time, tuning: tuning, format: format))
            var recorded = SoundSamples(silenceOf: Int(buffer.frameLength))
            recorded.add(Soundtrack(emitters), at: time, tuning: tuning)
            #expect(Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength))) == recorded.frames[0])
        }
    }

    @Test func limiterKeepsVoiceAndStopsClipping() {
        var samples: [Float] = [0.3, -0.7, 1.4, -3]
        Soundtrack.limit(&samples)
        #expect(samples[0] == 0.3 && samples[1] == -0.7)
        #expect(samples.allSatisfy { abs($0) < 1 })
        #expect(samples[3] < samples[1])
    }

    @Test func microphoneSamplesSurviveTheTrip() throws {
        var voice = SoundSamples(silenceOf: 960)
        voice.frames[0] = (0..<960).map { sin(Float($0) / 20) * 0.4 }
        let copy = try #require(SoundSamples(voice.buffer(at: .zero)))
        #expect(copy.rate == rate && copy.channels == 1)
        #expect(zip(voice.frames[0], copy.frames[0]).allSatisfy { abs($0 - $1) < 0.001 })
    }
}
