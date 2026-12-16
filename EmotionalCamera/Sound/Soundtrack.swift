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
        case chimes, glints, rustle, drops, breeze
    }

    private struct Note {
        var time: Double
        var sound: [Float]
        var gain: Float
    }

    private let ambiences: [(kind: Ambience, seed: UInt64)]
    private let shows: [FireworkShow]
    private let salutes: [ParticleField]
    private var bank: SoundBank { SoundBank.shared }
    private(set) var bell: Bell.Kind?
    private var events: [Note] = []

    var isEmpty: Bool { ambiences.isEmpty && shows.isEmpty && salutes.isEmpty && bell == nil }

    init(_ emitters: [Emitter] = [], motion: Bell? = Bell(at: 0), since start: Double = 0, continuing previous: Soundtrack? = nil) {
        ambiences = emitters.compactMap { emitter in emitter.sound.map { ($0, emitter.seed) } }
        shows = emitters.compactMap { emitter in
            if case let .show(kinds) = emitter.mechanic { FireworkShow(kinds: kinds, seed: emitter.seed) } else { nil }
        }
        salutes = emitters.compactMap { emitter in
            if case .firework = emitter.mechanic { ParticleField(emitter, slices: [0], height: Renderer.height) } else { nil }
        }
        for emitter in emitters {
            if case let .bell(kind) = emitter.mechanic {
                bell = kind
                if let previous, previous.bell == kind {
                    events = previous.events
                } else if let motion {
                    update(motion, since: start)
                }
            }
        }
    }

    /// Times in the mix are relative to the first camera frame. Keep the tails of past rings.
    mutating func update(_ motion: Bell, since start: Double, strike: Bool = false) {
        guard let bell else { return }
        let time = motion.time - start
        let sound = bank.bells[bell.rawValue]
        events.removeAll { $0.time >= time || $0.time < time - 6.4 }
        if strike { events.append(Note(time: time, sound: sound, gain: 0.58)) }
        motion.turns { moment, gain in
            events.append(Note(time: moment - start, sound: sound, gain: gain))
        }
    }

    /// Buffer times are camera timestamps. Without a timeline, the clocks coincide.
    func add(to samples: inout [Float], at time: Double, rate: Double, tuning: EffectTuning, timeline: EffectClock.Timeline? = nil) {
        samples.withUnsafeMutableBufferPointer { add(to: $0, at: time, rate: rate, tuning: tuning, timeline: timeline) }
    }

    func add(to output: UnsafeMutableBufferPointer<Float>, at time: Double, rate: Double, tuning: EffectTuning, timeline: EffectClock.Timeline? = nil) {
        guard tuning.sound > 0, !isEmpty, let base = output.baseAddress else { return }
        let stop = time + Double(output.count) / rate
        let end = timeline?.effectTime(at: stop) ?? stop
        func mix(_ note: Note) {
            guard note.time < end else { return }
            let onset = timeline?.cameraTime(at: note.time) ?? note.time
            let offset = Int(((onset - time) * rate).rounded())
            let from = max(0, -offset), to = max(0, offset)
            let count = min(note.sound.count - from, output.count - to)
            guard count > 0 else { return }
            var gain = note.gain * tuning.sound
            note.sound.withUnsafeBufferPointer { sound in
                vDSP_vsma(sound.baseAddress! + from, 1, &gain, base + to, 1, base + to, 1, vDSP_Length(count))
            }
        }
        for event in events { mix(event) }
        // Include notes still audible at the buffer start, even if the slider moved since onset.
        func past(_ seconds: Double) -> Double { timeline?.effectTime(at: time - seconds) ?? time - seconds }
        for show in shows { notes(of: show, until: end, from: past(2.4), tuning: tuning, mix) }
        for field in salutes {
            field.bursts(in: past(1.8)..<end, tuning: tuning) { moment, index in
                mix(Note(time: moment, sound: bank.booms[index % 3], gain: 0.5))
            }
        }
        for ambience in ambiences { notes(of: ambience.kind, seed: ambience.seed, until: end, from: past, rate: SoundBank.rate, tuning: tuning, mix) }
    }

    private func notes(of show: FireworkShow, until end: Double, from start: Double, tuning: EffectTuning, _ mix: (Note) -> Void) {
        show.forEachLaunch(in: start - 3.1..<end, tuning: tuning) { shell in
            let burst = shell.launch + Double(shell.rise), kind = shell.kind
            let loudness = min(1.2, shell.scale)
            mix(Note(time: shell.launch, sound: bank.launch, gain: 0.5))
            mix(Note(time: burst, sound: bank.booms[Int(shell.seed % 3)], gain: 0.75 * loudness))
            if kind.glitters { mix(Note(time: burst + 0.15, sound: bank.sizzle, gain: 0.05)) }
            if kind.crackles {
                for star in 0..<kind.stars {
                    let moment = burst + 0.75 + Double(shell.phase(ofStar: star)) * 1.1
                    mix(Note(time: moment, sound: bank.pops[Int(star % 4)], gain: 0.14 + 0.02 * Float(star % 7)))
                }
            }
            if kind.split > 0 {
                for crack in 0..<8 { mix(Note(time: burst + Double(kind.split) + Double(crack) * 0.007, sound: bank.pops[crack % 4], gain: 0.2)) }
            }
            if kind.blinks {
                for tick in 0..<24 { mix(Note(time: burst + 0.3 + Double(tick) * 0.085, sound: bank.pops[tick % 4], gain: 0.04)) }
            }
        }
    }

    private func notes(of kind: Ambience, seed: UInt64, until end: Double, from past: (Double) -> Double, rate: Double, tuning: EffectTuning, _ mix: (Note) -> Void) {
        let (sounds, interval, gain): ([[Float]], Double, Float) = switch kind {
        case .chimes: (bank.chimes, 0.55, 0.07)
        case .glints: (bank.glints, 0.3, 0.035)
        case .rustle: (bank.rustles, 0.09, 0.052)
        case .drops: (bank.drops, 0.42, 0.062)
        case .breeze: (bank.breeze, 0.92, 0.048)
        }
        let first = max(0, Int(past(Double(sounds[0].count) / rate) / interval)), last = Int(end / interval)
        guard first <= last else { return }
        for index in first...last {
            var random = SplitMix(state: seed &+ UInt64(index) &* 104_729)
            guard Float.random(in: 0..<1, using: &random) < tuning.amount else { continue }
            let time = (Double(index) + .random(in: 0..<0.9, using: &random)) * interval
            let sound = sounds[Int.random(in: 0..<sounds.count, using: &random)]
            mix(Note(time: time, sound: sound, gain: gain * .random(in: 0.4...1, using: &random)))
        }
    }

    /// Keeps loud moments below full scale without changing quiet ones.
    static func limit(_ samples: inout [Float]) {
        samples.withUnsafeMutableBufferPointer { limit($0) }
    }

    static func limit(_ samples: UnsafeMutableBufferPointer<Float>) {
        for index in samples.indices where abs(samples[index]) > 0.75 {
            let value = samples[index]
            samples[index] = copysign(0.75 + 0.24 * tanh((abs(value) - 0.75) / 0.24), value)
        }
    }
}
