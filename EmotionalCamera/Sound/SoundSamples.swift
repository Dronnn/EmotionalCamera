//
//  SoundSamples.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation
import CoreMedia

/// Sound as numbers: from a microphone buffer, through the mixer, to the movie writer.
nonisolated struct SoundSamples {
    typealias Buffer = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>

    var rate: Double
    var channels: Int
    /// The left channel, or the only one; the effects are added to all channels alike.
    var frames: [[Float]]
    private var format: AVAudioFormat?

    init(silenceOf count: Int, rate: Double = SoundBank.rate) {
        self.rate = rate
        channels = 1
        frames = [[Float](repeating: 0, count: count)]
        format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: 1, interleaved: true)
    }

    mutating func silence(_ count: Int) {
        if channels != 1 || rate != SoundBank.rate {
            self = SoundSamples(silenceOf: count)
        } else if frames[0].count == count {
            frames[0].withUnsafeMutableBufferPointer { $0.update(repeating: 0) }
        } else {
            frames[0].removeAll(keepingCapacity: true)
            frames[0].append(contentsOf: repeatElement(0, count: count))
        }
    }

    init?(_ buffer: Buffer) {
        self.init(silenceOf: 0)
        guard read(buffer) else { return nil }
    }

    /// Reuse the channel buffers as long as the microphone format stays the same.
    mutating func read(_ buffer: Buffer) -> Bool {
        buffer.withUnsafeSampleBuffer { sample in
            guard let input = sample.formatDescription?.audioStreamBasicDescription, let data = sample.dataBuffer,
                  input.mFormatID == kAudioFormatLinearPCM, input.mChannelsPerFrame > 0,
                  input.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
                  input.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0 || input.mChannelsPerFrame == 1
            else { return false }
            let isFloat = input.mFormatFlags & kAudioFormatFlagIsFloat != 0
            let count = sample.numSamples
            guard input.mBitsPerChannel == (isFloat ? 32 : 16),
                  data.dataLength == count * Int(input.mChannelsPerFrame) * (isFloat ? 4 : 2)
            else { return false }
            if rate != input.mSampleRate || channels != Int(input.mChannelsPerFrame) {
                rate = input.mSampleRate
                channels = Int(input.mChannelsPerFrame)
                frames = Array(repeating: [], count: channels)
                format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: input.mChannelsPerFrame, interleaved: true)
            }
            do {
                try data.withContiguousStorage { bytes in
                    for channel in frames.indices {
                        if frames[channel].count != count { frames[channel] = [Float](repeating: 0, count: count) }
                        frames[channel].withUnsafeMutableBufferPointer { samples in
                            if isFloat {
                                let values = bytes.bindMemory(to: Float.self)
                                for index in 0..<count { samples[index] = values[index * channels + channel] }
                            } else {
                                let values = bytes.bindMemory(to: Int16.self)
                                for index in 0..<count { samples[index] = Float(values[index * channels + channel]) / 32768 }
                            }
                        }
                    }
                }
                return true
            } catch {
                return false
            }
        }
    }

    mutating func add(_ soundtrack: Soundtrack, at time: Double, tuning: EffectTuning) {
        for channel in frames.indices {
            soundtrack.add(to: &frames[channel], at: time, rate: rate, tuning: tuning)
            Soundtrack.limit(&frames[channel])
        }
    }

    /// 16-bit interleaved samples.
    func buffer(at time: CMTime) throws -> Buffer {
        let count = frames[0].count
        guard let format else { throw RendererError.setup }
        let data = try CMBlockBuffer(length: count * channels * MemoryLayout<Int16>.stride, flags: .assureMemoryNow)
        try data.withUnsafeMutableBytes { bytes in
            let values = bytes.bindMemory(to: Int16.self)
            for (channel, samples) in frames.enumerated() {
                for index in 0..<count { values[index * channels + channel] = Int16(max(-1, min(1, samples[index])) * 32767) }
            }
        }
        let sample = try CMSampleBuffer(dataBuffer: data, formatDescription: format.formatDescription, numSamples: count,
                                        presentationTimeStamp: time, packetDescriptions: [])
        return Buffer(unsafeBuffer: sample)
    }
}
