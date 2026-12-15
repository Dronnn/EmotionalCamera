//
//  SoundSamples.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Sound as numbers: from a microphone buffer, through the mixer, to the movie writer.
nonisolated struct SoundSamples {
    typealias Buffer = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>

    var rate: Double
    var channels: Int
    /// The left channel, or the only one; the effects are added to all channels alike.
    var frames: [[Float]]

    init(silenceOf count: Int, rate: Double = SoundBank.rate) {
        self.rate = rate
        channels = 1
        frames = [[Float](repeating: 0, count: count)]
    }

    /// Returns nil for formats that are not plain interleaved numbers.
    init?(_ buffer: Buffer) {
        let content: (AudioStreamBasicDescription, [UInt8])? = buffer.withUnsafeSampleBuffer { sample in
            guard let format = sample.formatDescription?.audioStreamBasicDescription, let data = sample.dataBuffer,
                  let bytes = try? data.dataBytes()
            else { return nil }
            return (format, [UInt8](bytes))
        }
        guard let (format, bytes) = content, format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0 || format.mChannelsPerFrame == 1
        else { return nil }
        rate = format.mSampleRate
        let channels = Int(format.mChannelsPerFrame)
        self.channels = channels
        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0
        let values: [Float]
        switch (isFloat, format.mBitsPerChannel) {
        case (true, 32): values = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        case (false, 16): values = bytes.withUnsafeBytes { $0.bindMemory(to: Int16.self).map { Float($0) / 32768 } }
        default: return nil
        }
        frames = (0..<channels).map { channel in stride(from: channel, to: values.count, by: channels).map { values[$0] } }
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
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: rate, channels: AVAudioChannelCount(channels), interleaved: true) else {
            throw RendererError.setup
        }
        var values = [Int16](repeating: 0, count: count * channels)
        for (channel, samples) in frames.enumerated() {
            for index in 0..<count { values[index * channels + channel] = Int16(max(-1, min(1, samples[index])) * 32767) }
        }
        let data = try CMBlockBuffer(length: values.count * 2)
        try values.withUnsafeBytes { try data.replaceDataBytes(with: $0) }
        let sample = try CMSampleBuffer(dataBuffer: data, formatDescription: format.formatDescription, numSamples: count,
                                        presentationTimeStamp: time, packetDescriptions: [])
        return Buffer(unsafeBuffer: sample)
    }
}
