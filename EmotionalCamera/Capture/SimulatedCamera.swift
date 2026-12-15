//
//  SimulatedCamera.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

#if targetEnvironment(simulator)
import AVFoundation
import UIKit

/// The simulator has no camera: a still frame and its mask are delivered 60 times a second.
/// `SIMULATED_FRAME` and `SIMULATED_MASK` in the environment may point to image files.
nonisolated final class SimulatedCamera {
    private let timer: any DispatchSourceTimer

    init(queue: DispatchSerialQueue, handler: @escaping @Sendable (CVReadOnlyPixelBuffer, SubjectMask?, CMTime) -> Void) {
        let size = CGRect(x: 0, y: 0, width: Renderer.width, height: Renderer.heightInPixels)
        let figure = [CGRect(x: 390, y: 560, width: 300, height: 380), CGRect(x: 190, y: 960, width: 700, height: 1400)]
        func image(_ key: String) -> CGImage? {
            ProcessInfo.processInfo.environment[key].flatMap(UIImage.init(contentsOfFile:))?.cgImage
        }
        func fill(_ image: CGImage, in context: CGContext) {
            let scale = max(size.width / Double(image.width), size.height / Double(image.height))
            let fitted = CGSize(width: Double(image.width) * scale, height: Double(image.height) * scale)
            context.draw(image, in: CGRect(origin: CGPoint(x: (size.width - fitted.width) / 2, y: (size.height - fitted.height) / 2), size: fitted))
        }
        let photo = image("SIMULATED_FRAME"), cutout = image("SIMULATED_MASK")
        let frame = Self.buffer(kCVPixelFormatType_32BGRA) { context in
            context.setFillColor(CGColor(srgbRed: 0.36, green: 0.33, blue: 0.42, alpha: 1))
            context.fill(size)
            if let photo { return fill(photo, in: context) }
            context.setFillColor(CGColor(srgbRed: 0.86, green: 0.7, blue: 0.62, alpha: 1))
            for part in figure { context.fillEllipse(in: part.flipped(in: size)) }
        }
        let mask = Self.buffer(kCVPixelFormatType_OneComponent8) { context in
            if let cutout { return fill(cutout, in: context) }
            context.setFillColor(gray: 1, alpha: 1)
            for part in figure { context.fillEllipse(in: part.flipped(in: size)) }
        }
        let subject = photo == nil || cutout != nil ? SubjectMask(buffer: mask, coverage: 0.3) : nil

        timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { handler(frame, subject, CMClockGetTime(CMClockGetHostTimeClock())) }
        timer.schedule(deadline: .now(), repeating: 1.0 / 60)
        timer.resume()
    }

    private static func buffer(_ format: OSType, draw: (CGContext) -> Void) -> CVReadOnlyPixelBuffer {
        let isMask = format == kCVPixelFormatType_OneComponent8
        let buffer = try! CVMutablePixelBuffer(CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: format),
            size: CVImageSize(width: Renderer.width, height: Renderer.heightInPixels),
            compatibility: .metalTexture
        ))
        buffer.withUnsafeBuffer { buffer in
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: Renderer.width, height: Renderer.heightInPixels,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: isMask ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: isMask ? CGImageAlphaInfo.alphaOnly.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            context.clear(CGRect(x: 0, y: 0, width: Renderer.width, height: Renderer.heightInPixels))
            draw(context)
        }
        return CVReadOnlyPixelBuffer(buffer)
    }
}

private nonisolated extension CGRect {
    func flipped(in frame: CGRect) -> CGRect {
        CGRect(x: minX, y: frame.height - maxY, width: width, height: height)
    }
}
#endif
