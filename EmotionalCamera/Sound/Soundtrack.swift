//
//  Soundtrack.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Accelerate
import Foundation

/// The sound of all active effects. It depends only on the effects and the time, like the picture,
/// so a burst is heard in the frame where it is seen.
nonisolated struct Soundtrack: Sendable {
    /// A repeated quiet sound of an effect without its own events.
    enum Ambience: Sendable {
        case chimes, glints, rustle
    }

    private struct Note {
        var time: Double
        var sound: [Float]
        var gain: Float
    }

    private let ambiences: [(kind: Ambience, seed: UInt64)]
    private let shows: [FireworkShow]
    private let salutes: [ParticleField]
    private let bank = SoundBank.shared

    var isEmpty: Bool { ambiences.isEmpty && shows.isEmpty && salutes.isEmpty }

    init(_ emitters: [Emitter] = []) {
        ambiences = emitters.compactMap { emitter in emitter.sound.map { ($0, emitter.seed) } }
        shows = emitters.compactMap { emitter in
            if case let .show(kinds) = emitter.mechanic { FireworkShow(kinds: kinds, seed: emitter.seed) } else { nil }
        }
        salutes = emitters.compactMap { emitter in
            if case .firework = emitter.mechanic { ParticleField(emitter, slices: [0], height: Renderer.height) } else { nil }
        }
    }

    /// Adds the sound to `samples`, which start at `time`.
    func add(to samples: inout [Float], at time: Double, rate: Double, tuning: EffectTuning) {
        guard tuning.sound > 0, !isEmpty, !samples.isEmpty else { return }
        let end = time + Double(samples.count) / rate
        var result = [Note]()
        for show in shows { result += notes(of: show, until: end, from: time, tuning: tuning) }
        for field in salutes {
            result += field.bursts(in: time - 2..<end, tuning: tuning).map { burst in
                Note(time: burst.time, sound: bank.booms[Int(burst.seed % 3)], gain: 0.5)
            }
        }
        for ambience in ambiences { result += notes(of: ambience.kind, seed: ambience.seed, until: end, from: time, tuning: tuning) }

        // The bank is made for 48 kHz. Other rates only shift the pitch a little.
        samples.withUnsafeMutableBufferPointer { output in
            for note in result {
                let offset = Int(((note.time - time) * rate).rounded())
                let from = max(0, -offset), to = max(0, offset)
                let count = min(note.sound.count - from, output.count - to)
                guard count > 0 else { continue }
                var gain = note.gain * tuning.sound
                note.sound.withUnsafeBufferPointer { sound in
                    vDSP_vsma(sound.baseAddress! + from, 1, &gain, output.baseAddress! + to, 1, output.baseAddress! + to, 1, vDSP_Length(count))
                }
            }
        }
    }

    private func notes(of show: FireworkShow, until end: Double, from start: Double, tuning: EffectTuning) -> [Note] {
        var notes: [Note] = []
        for shell in show.launches(in: start - 6..<end, tuning: tuning) {
            let burst = shell.launch + Double(shell.rise), kind = shell.kind
            let loudness = min(1.2, shell.scale)
            notes.append(Note(time: shell.launch, sound: bank.launch, gain: 0.5))
            notes.append(Note(time: burst, sound: bank.booms[Int(shell.seed % 3)], gain: 0.75 * loudness))
            if kind.glitters { notes.append(Note(time: burst + 0.15, sound: bank.sizzle, gain: 0.05)) }
            if kind.crackles {
                for star in 0..<kind.stars {
                    let moment = burst + 0.75 + Double(shell.phase(ofStar: star)) * 1.1
                    notes.append(Note(time: moment, sound: bank.pops[Int(star % 4)], gain: 0.14 + 0.02 * Float(star % 7)))
                }
            }
            if kind.split > 0 {
                for crack in 0..<8 { notes.append(Note(time: burst + Double(kind.split) + Double(crack) * 0.007, sound: bank.pops[crack % 4], gain: 0.2)) }
            }
            if kind.blinks {
                for tick in 0..<24 { notes.append(Note(time: burst + 0.3 + Double(tick) * 0.085, sound: bank.pops[tick % 4], gain: 0.04)) }
            }
        }
        return notes.filter { $0.time < end && $0.time + Double($0.sound.count) / SoundBank.rate > start }
    }

    private func notes(of kind: Ambience, seed: UInt64, until end: Double, from start: Double, tuning: EffectTuning) -> [Note] {
        let (sounds, interval, gain): ([[Float]], Double, Float) = switch kind {
        case .chimes: (bank.chimes, 0.55, 0.07)
        case .glints: (bank.glints, 0.3, 0.035)
        case .rustle: (bank.rustles, 0.07, 0.07)
        }
        let first = max(0, Int((start - 2) / interval)), last = Int(end / interval)
        guard first <= last else { return [] }
        return (first...last).compactMap { index in
            var random = SplitMix(state: seed &+ UInt64(index) &* 104_729)
            guard Float.random(in: 0..<1, using: &random) < tuning.amount else { return nil }
            let time = (Double(index) + .random(in: 0..<0.9, using: &random)) * interval
            let sound = sounds[Int.random(in: 0..<sounds.count, using: &random)]
            return Note(time: time, sound: sound, gain: gain * .random(in: 0.4...1, using: &random))
        }
    }

    /// Keeps loud moments below full scale without changing quiet ones.
    static func limit(_ samples: inout [Float]) {
        for index in samples.indices where abs(samples[index]) > 0.75 {
            let value = samples[index]
            samples[index] = copysign(0.75 + 0.24 * tanh((abs(value) - 0.75) / 0.24), value)
        }
    }
}
