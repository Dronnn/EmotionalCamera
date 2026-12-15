//
//  SubjectMasker.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import Accelerate
import CoreVideo
import Vision

nonisolated struct SubjectMask: Sendable {
    let buffer: CVReadOnlyPixelBuffer
    /// Share of the frame taken by the subject.
    let coverage: Float
}

/// Finds whoever is in front of the camera: a person first, otherwise any foreground subject, such as a cat.
actor SubjectMasker {
    private let personRequest: GeneratePersonSegmentationRequest
    private var looksForAnything = false
    private var emptyResults = 0
    private var personResults = 0
    private var framesSinceProbe = 0

    init() {
        personRequest = GeneratePersonSegmentationRequest()
        personRequest.qualityLevel = .balanced
        personRequest.outputPixelFormatType = kCVPixelFormatType_OneComponent8
    }

    func mask(in frame: CVReadOnlyPixelBuffer) async throws -> SubjectMask? {
        let handler = frame.withUnsafeBuffer { ImageRequestHandler($0) }
        guard looksForAnything else {
            let person = try await person(with: handler)
            emptyResults = person.coverage < 0.02 ? emptyResults + 1 : 0
            if emptyResults >= 3 {
                looksForAnything = true
                personResults = 0
                framesSinceProbe = 0
            }
            return person
        }

        framesSinceProbe += 1
        if framesSinceProbe >= 15 {
            framesSinceProbe = 0
            let person = try await person(with: handler)
            personResults = person.coverage > 0.05 ? personResults + 1 : 0
            if personResults >= 2 {
                looksForAnything = false
                emptyResults = 0
                return person
            }
        }
        guard let subjects = try await handler.perform(GenerateForegroundInstanceMaskRequest()) else { return nil }
        let buffer = try Self.eightBit(subjects.generateMask(for: subjects.allInstances))
        return SubjectMask(buffer: buffer, coverage: buffer.withUnsafeBuffer { Self.coverage(of: $0) })
    }

    private func person(with handler: ImageRequestHandler) async throws -> SubjectMask {
        let buffer = try await handler.perform(personRequest).pixelBuffer
        return SubjectMask(buffer: buffer, coverage: buffer.withUnsafeBuffer { Self.coverage(of: $0) })
    }

    /// Not every GPU can filter the 32-bit float masks that Vision returns here.
    private static func eightBit(_ mask: CVPixelBuffer) throws -> CVReadOnlyPixelBuffer {
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let output = try CVMutablePixelBuffer(CVPixelBufferCreationAttributes(
            pixelFormatType: CVPixelFormatType(rawValue: kCVPixelFormatType_OneComponent8),
            size: CVImageSize(width: width, height: height),
            compatibility: .metalTexture
        ))
        output.withUnsafeBuffer { output in
            CVPixelBufferLockBaseAddress(mask, .readOnly)
            CVPixelBufferLockBaseAddress(output, [])
            defer {
                CVPixelBufferUnlockBaseAddress(output, [])
                CVPixelBufferUnlockBaseAddress(mask, .readOnly)
            }
            var from = vImage_Buffer(data: CVPixelBufferGetBaseAddress(mask), height: UInt(height), width: UInt(width), rowBytes: CVPixelBufferGetBytesPerRow(mask))
            var to = vImage_Buffer(data: CVPixelBufferGetBaseAddress(output), height: UInt(height), width: UInt(width), rowBytes: CVPixelBufferGetBytesPerRow(output))
            vImageConvert_PlanarFtoPlanar8(&from, &to, 1, 0, vImage_Flags(kvImageNoFlags))
        }
        return CVReadOnlyPixelBuffer(output)
    }

    /// Samples an 8-bit mask on a coarse grid.
    private static func coverage(of buffer: CVPixelBuffer) -> Float {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(buffer)?.assumingMemoryBound(to: UInt8.self) else { return 0 }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer), row = CVPixelBufferGetBytesPerRow(buffer)
        var covered = 0, total = 0
        for y in stride(from: 4, to: height, by: 8) {
            for x in stride(from: 4, to: width, by: 8) {
                covered += base[y * row + x] > 127 ? 1 : 0
                total += 1
            }
        }
        return total == 0 ? 0 : Float(covered) / Float(total)
    }
}
