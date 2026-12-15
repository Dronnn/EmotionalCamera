//
//  BellTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import Testing
@testable import EmotionalCamera

struct BellTests {
    @Test func ringsAtEachTurnAndSettles() {
        let bell = Bell(at: 100)
        var turns = 0, previous: Float = 1
        bell.turns { time, gain in
            let before = bell.position(at: time - 0.01).rotation
            let angle = bell.position(at: time).rotation
            let after = bell.position(at: time + 0.01).rotation
            #expect((angle - before) * (angle - after) > 0)
            #expect(gain < previous)
            previous = gain
            turns += 1
        }
        #expect(turns >= 5)
        #expect(abs(bell.position(at: 120).rotation) < 0.001)
    }

    @Test func dragLeavesTheBellBehindTheHook() {
        var bell = Bell(at: 0)
        var target = bell.placement
        target.center.x += 0.2
        bell.move(to: target, at: 15)
        #expect(bell.position(at: 15).center.x < target.center.x)
        #expect(bell.position(at: 15.5).center.x > target.center.x)
        var loudest: Float = 0
        bell.turns { _, gain in loudest = max(loudest, gain) }
        #expect(loudest > 0.25)
    }

    @MainActor
    @Test func selectionMovesTurnsAndRemovesTheBell() throws {
        let model = CameraModel()
        model.choose(0, of: Effect.bell)
        let start = try #require(model.bell?.placement)
        _ = model.tap(at: [0.1, 1])
        #expect(!model.isBellSelected)
        _ = model.tap(at: start.center)
        #expect(model.isBellSelected)
        model.beginMoving(at: start.center)
        model.move(.init(translation: [-0.2, 0.1], anchor: start.center))
        model.endMoving()
        model.turnSelected(scaledBy: 1.5, rotatedBy: 0.4)
        let moved = try #require(model.bell?.placement)
        #expect(moved.center == start.center + [-0.2, 0.1])
        #expect(moved.width == start.width * 1.5)
        #expect(moved.rotation == 0.4)
        model.choose(2, of: Effect.bell)
        #expect(model.bell?.placement == moved)
        model.removeSelected()
        #expect(model.look(of: Effect.bell) == nil)
        #expect(model.bell == nil)
        #expect(!model.isBellSelected)
    }

    @Test func tapUsesTheSameHostTimeInPreviewAndRecording() throws {
        let start = 100_000.0, rate = SoundBank.rate
        var motion = Bell(at: start)
        let emitters = Effect.bell.looks[1].emitters
        var sound = Soundtrack(emitters, motion: motion, since: start)
        motion.strike(at: start + 12.005)
        sound.update(motion, since: start, strike: true)
        let tuning = EffectTuning(sound: 0.6)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let live = try #require(LiveSound.buffer(sound, at: 12, tuning: tuning, format: format))
        let samples = Array(UnsafeBufferPointer(start: live.floatChannelData![0], count: Int(live.frameLength)))
        let continued = Soundtrack(emitters, motion: motion, since: start, continuing: sound)
        var recorded = SoundSamples(silenceOf: samples.count)
        recorded.add(continued, at: 12, tuning: tuning)
        #expect(samples == recorded.frames[0])
        #expect(samples.prefix(240).allSatisfy { $0 == 0 })
        #expect(samples.dropFirst(240).contains { abs($0) > 0.05 })
    }
}
