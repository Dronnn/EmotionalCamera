//
//  PixelBuffer+Testing.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreVideo
@testable import EmotionalCamera

typealias Pixel = (red: UInt8, green: UInt8, blue: UInt8)

/// Builds a test image; `color` gets coordinates from 0 to 1.
func makeBuffer(width: Int = 270, height: Int = 480, color: (Double, Double) -> Pixel) throws -> CVReadOnlyPixelBuffer {
    try makeBuffer(width: width, height: height, format: kCVPixelFormatType_32BGRA) { pointer, x, y in
        let pixel = color(x, y)
        pointer[0] = pixel.blue
        pointer[1] = pixel.green
        pointer[2] = pixel.red
        pointer[3] = 255
    }
}

func makeMask(width: Int = 270, height: Int = 480, _ isSubject: (Double, Double) -> Bool) throws -> CVReadOnlyPixelBuffer {
    try makeBuffer(width: width, height: height, format: kCVPixelFormatType_OneComponent8) { pointer, x, y in
        pointer[0] = isSubject(x, y) ? 255 : 0
    }
}

private func makeBuffer(width: Int, height: Int, format: OSType, fill: (UnsafeMutablePointer<UInt8>, Double, Double) -> Void) throws -> CVReadOnlyPixelBuffer {
    let output = try CVMutablePixelBuffer(CVPixelBufferCreationAttributes(
        pixelFormatType: CVPixelFormatType(rawValue: format),
        size: CVImageSize(width: width, height: height),
        compatibility: .metalTexture
    ))
    output.withUnsafeBuffer { buffer in
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let row = CVPixelBufferGetBytesPerRow(buffer), step = format == kCVPixelFormatType_32BGRA ? 4 : 1
        for y in 0..<height {
            for x in 0..<width {
                fill(base + y * row + x * step, (Double(x) + 0.5) / Double(width), (Double(y) + 0.5) / Double(height))
            }
        }
    }
    return CVReadOnlyPixelBuffer(output)
}
