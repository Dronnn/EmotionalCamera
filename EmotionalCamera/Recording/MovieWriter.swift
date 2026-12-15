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
    private let video: AVAssetWriterInputPixelBufferAdaptor
    private let audio: AVAssetWriterInput?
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
        video = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: videoInput, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: resolution.width,
            kCVPixelBufferHeightKey as String: resolution.height,
            kCVPixelBufferMetalCompatibilityKey as String: true,
        ])
        audio = audioSettings.map { settings in
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: settings)
            input.expectsMediaDataInRealTime = true
            return input
        }
        for input in [videoInput, audio].compactMap(\.self) {
            guard writer.canAdd(input) else { throw RendererError.setup }
            writer.add(input)
        }
        guard writer.startWriting() else { throw writer.error ?? RendererError.setup }
    }

    func makePicture() throws -> Picture {
        var pixels: CVPixelBuffer?
        if let pool = video.pixelBufferPool { CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixels) }
        guard let pixels else { throw RendererError.setup }
        return Picture(pixels)
    }

    /// Call when a frame is sent to the GPU, so that sound recorded meanwhile is kept.
    func startSessionIfNeeded(at time: CMTime) {
        guard start == nil else { return }
        start = time
        writer.startSession(atSourceTime: time)
    }

    func append(_ frame: Picture, at time: CMTime) throws {
        if try isReady(video.assetWriterInput) {
            guard video.append(frame.pixels, withPresentationTime: time) else { throw writer.error ?? RendererError.setup }
            isEmpty = false
        } else {
            droppedFrames += 1
        }
    }

    func append(_ sound: Sound, at time: CMTime) throws {
        guard let audio, let start, time >= start else { return }
        if try isReady(audio) {
            guard audio.append(sound.sample) else { throw writer.error ?? RendererError.setup }
        } else {
            droppedSounds += 1
        }
    }

    private func isReady(_ input: AVAssetWriterInput) throws -> Bool {
        if writer.status != .writing { throw writer.error ?? RendererError.setup }
        return input.isReadyForMoreMediaData
    }

    func cancel() {
        writer.cancelWriting()
        try? FileManager.default.removeItem(at: url)
    }

    func finish() async throws {
        if writer.status == .writing {
            video.assetWriterInput.markAsFinished()
            audio?.markAsFinished()
            await writer.finishWriting()
        }
        guard writer.status == .completed else { throw writer.error ?? RendererError.setup }
    }
}
