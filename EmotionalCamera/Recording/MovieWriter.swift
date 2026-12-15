//
//  MovieWriter.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import AVFoundation

/// Writes composited frames and microphone samples to an MP4 file with their capture timestamps.
/// Not thread-safe: it belongs to the camera engine.
nonisolated final class MovieWriter {
    static let colors = [
        AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
        AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
        AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
    ]

    let url: URL
    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput.PixelBufferReceiver
    private let audio: AVAssetWriterInput.SampleBufferReceiver?
    private var start: CMTime?
    var hasFailed: Bool { writer.status == .failed }
    private(set) var isEmpty = true
    var hasSound: Bool { audio != nil }
    private(set) var droppedFrames = 0
    private(set) var droppedSounds = 0

    init(url: URL, resolution: Resolution, audioSettings: [String: Any]?) throws {
        self.url = url
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        self.writer = writer
        // If the app is closed or the writer fails, the file can be played up to the last fragment.
        writer.movieFragmentInterval = CMTime(seconds: 2, preferredTimescale: 600)

        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: resolution.codec,
            AVVideoWidthKey: resolution.width,
            AVVideoHeightKey: resolution.height,
            AVVideoColorPropertiesKey: Self.colors,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: resolution.bitRate(resolution.codec),
                AVVideoExpectedSourceFrameRateKey: 60,
                // With reordered frames a missing frame can break the next fragment, and the whole recording with it (-16341).
                AVVideoAllowFrameReorderingKey: false,
            ],
        ])
        // Without this the writer holds back one track to wait for the other, and live frames are lost.
        videoInput.expectsMediaDataInRealTime = true
        let attributes = CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_32BGRA),
            size: CVImageSize(width: resolution.width, height: resolution.height),
            compatibility: .metalTexture
        )
        video = writer.inputPixelBufferReceiver(for: videoInput, pixelBufferAttributes: attributes)
        audio = audioSettings.map { settings in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            return writer.inputReceiver(for: input)
        }
        try writer.start()
    }

    func makeBuffer() throws -> CVMutablePixelBuffer {
        guard let pool = video.pixelBufferPool else { throw RendererError.setup }
        return try pool.makeMutablePixelBuffer()
    }

    /// Call when a frame is sent to the GPU, so that sound recorded meanwhile is kept.
    func startSessionIfNeeded(at time: CMTime) {
        guard start == nil else { return }
        start = time
        writer.startSession(atSourceTime: time)
    }

    func append(_ frame: CVReadOnlyPixelBuffer, at time: CMTime) throws {
        if try video.appendImmediately(frame, with: time) { isEmpty = false } else { droppedFrames += 1 }
    }

    func append(_ sound: CMReadySampleBuffer<CMSampleBuffer.DynamicContent>, at time: CMTime) throws {
        guard let audio, let start, time >= start else { return }
        if try !audio.appendImmediately(sound) { droppedSounds += 1 }
    }

    func cancel() {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url)
    }

    func finish() async throws {
        video.finish()
        audio?.finish()
        await writer.finishWriting()
        if let error = writer.error { throw error }
    }
}
