//
//  Samples.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// A picture that nobody changes any more, so any thread may read it.
nonisolated struct Picture: @unchecked Sendable {
    let pixels: CVPixelBuffer

    init(_ pixels: CVPixelBuffer) {
        self.pixels = pixels
    }

    /// An empty picture that the GPU can read and draw.
    init(width: Int, height: Int, format: OSType) throws {
        var pixels: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, format, [
            kCVPixelBufferMetalCompatibilityKey: true, kCVPixelBufferIOSurfacePropertiesKey: [:] as [String: Any],
        ] as CFDictionary, &pixels)
        guard let pixels else { throw RendererError.setup }
        self.pixels = pixels
    }
}

/// A piece of sound that nobody changes any more.
nonisolated struct Sound: @unchecked Sendable {
    let sample: CMSampleBuffer

    init(_ sample: CMSampleBuffer) {
        self.sample = sample
    }
}
