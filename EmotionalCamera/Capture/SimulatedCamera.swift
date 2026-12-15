//
//  SimulatedCamera.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

#if targetEnvironment(simulator)
import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo

/// The simulator has no camera: looped clips replace it, one for each side, with a ready subject mask.
///
/// The clips live next to the repository in `SimulatorFootage`: `front.mp4`, `front-mask.mp4`, `back.mp4`, `back-mask.mp4`.
/// Without them a drawn figure is shown, which is enough for tests.
nonisolated final class SimulatedCamera {
    typealias Handler = @Sendable (CVReadOnlyPixelBuffer, SubjectMask?, CMTime) -> Void

    private let task: Task<Void, Never>

    init(position: AVCaptureDevice.Position, resolution: RecordingResolution = .fullHD, queue: DispatchSerialQueue, handler: @escaping Handler) {
        let folder = URL(filePath: #filePath).appending(path: "../../../../SimulatorFootage").standardizedFileURL
        let name = position == .front ? "front" : "back"
        let picture = folder.appending(path: "\(name).mp4"), mask = folder.appending(path: "\(name)-mask.mp4")
        let deliver: @Sendable (CVReadOnlyPixelBuffer, SubjectMask?) -> Void = { frame, mask in
            queue.async { handler(frame, mask, CMClockGetTime(CMClockGetHostTimeClock())) }
        }
        task = Task.detached {
            if resolution == .fullHD, FileManager.default.fileExists(atPath: picture.path()) {
                while !Task.isCancelled {
                    do {
                        try await Self.play(picture, mask: mask, deliver: deliver)
                    } catch {
                        return
                    }
                }
            } else {
                let figure = Self.figure(isFront: position == .front, resolution: resolution)
                while !Task.isCancelled {
                    deliver(figure.frame, figure.mask)
                    try? await Task.sleep(for: .seconds(1.0 / 60))
                }
            }
        }
    }

    deinit {
        task.cancel()
    }

    /// Plays a clip once, 60 frames per second; a clip with fewer frames repeats them.
    private static func play(_ picture: URL, mask: URL, deliver: (CVReadOnlyPixelBuffer, SubjectMask?) -> Void) async throws {
        let pictures = try await reader(for: picture), masks = try await reader(for: mask)
        let clock = ContinuousClock(), start = clock.now
        var tick = 0
        while let sample = try await pictures.provider.next() {
            let shape = try await masks.provider.next().flatMap(pixels).map { SubjectMask(buffer: $0, coverage: 1) }
            guard let frame = pixels(sample) else { continue }
            let end = sample.presentationTimeStamp.seconds + 1.0 / 24
            while Double(tick) / 60 < end {
                try await Task.sleep(until: start + .seconds(Double(tick) / 60), clock: clock)
                deliver(frame, shape)
                tick += 1
            }
        }
    }

    private typealias Sample = CMReadySampleBuffer<CMSampleBuffer.DynamicContent>

    private static func reader(for url: URL) async throws -> (reader: AVAssetReader, provider: AVAssetReaderOutput.Provider<Sample>) {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw CameraEngine.Failure.noCamera }
        let reader = try AVAssetReader(asset: asset)
        let provider = reader.outputProvider(for: AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ]))
        try reader.start()
        return (reader, provider)
    }

    private static func pixels(_ sample: Sample) -> CVReadOnlyPixelBuffer? {
        sample.withUnsafeSampleBuffer { sample in
            guard let image = sample.imageBuffer else { return nil }
            nonisolated(unsafe) let buffer = image
            return CVReadOnlyPixelBuffer(unsafeBuffer: buffer)
        }
    }

    private static func figure(isFront: Bool, resolution: RecordingResolution) -> (frame: CVReadOnlyPixelBuffer, mask: SubjectMask) {
        let size = CGRect(x: 0, y: 0, width: Renderer.width, height: Renderer.heightInPixels)
        let parts = [CGRect(x: 390, y: 980, width: 300, height: 380), CGRect(x: 190, y: -440, width: 700, height: 1400)]
        let frame = buffer(kCVPixelFormatType_32BGRA, resolution: resolution) { context in
            context.setFillColor(isFront ? CGColor(srgbRed: 0.36, green: 0.33, blue: 0.42, alpha: 1) : CGColor(srgbRed: 0.25, green: 0.38, blue: 0.36, alpha: 1))
            context.fill(size)
            context.setFillColor(CGColor(srgbRed: 0.86, green: 0.7, blue: 0.62, alpha: 1))
            parts.forEach(context.fillEllipse)
        }
        let mask = buffer(kCVPixelFormatType_OneComponent8) { context in
            context.setFillColor(gray: 1, alpha: 1)
            parts.forEach(context.fillEllipse)
        }
        return (frame, SubjectMask(buffer: mask, coverage: 0.3))
    }

    private static func buffer(_ format: OSType, resolution: RecordingResolution = .fullHD, draw: (CGContext) -> Void) -> CVReadOnlyPixelBuffer {
        let isMask = format == kCVPixelFormatType_OneComponent8
        let buffer = try! CVMutablePixelBuffer(CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: format),
            size: CVImageSize(width: resolution.width, height: resolution.height),
            compatibility: .metalTexture
        ))
        buffer.withUnsafeBuffer { buffer in
            CVPixelBufferLockBaseAddress(buffer, [])
            defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(buffer), width: resolution.width, height: resolution.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                space: isMask ? CGColorSpaceCreateDeviceGray() : CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: isMask ? CGImageAlphaInfo.none.rawValue : CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            )!
            context.clear(CGRect(x: 0, y: 0, width: resolution.width, height: resolution.height))
            let scale = CGFloat(resolution.width) / CGFloat(Renderer.width)
            context.scaleBy(x: scale, y: scale)
            draw(context)
        }
        return CVReadOnlyPixelBuffer(buffer)
    }
}
#endif
