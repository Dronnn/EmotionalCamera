//
//  CaptureDelegate.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Passes camera and microphone samples to the engine. Both outputs deliver on the engine's own queue.
nonisolated final class CaptureDelegate: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    weak let engine: CameraEngine?

    init(engine: CameraEngine) {
        self.engine = engine
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let source = ObjectIdentifier(output)
        engine?.assumeIsolated { $0.lostFrame(from: source) }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let time = sampleBuffer.presentationTimeStamp
        if output is AVCaptureAudioDataOutput {
            nonisolated(unsafe) let sample = sampleBuffer
            let sound = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>(unsafeBuffer: sample)
            engine?.assumeIsolated { $0.consume(sound: sound, at: time) }
        } else if let image = sampleBuffer.imageBuffer {
            nonisolated(unsafe) let image = image
            let frame = CVReadOnlyPixelBuffer(unsafeBuffer: image)
            let source = ObjectIdentifier(output)
            engine?.assumeIsolated { $0.consume(frame, from: source, at: time) }
        }
    }
}
