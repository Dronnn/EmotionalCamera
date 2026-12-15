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
    let buffer: Picture
    /// Share of the frame taken by the subject.
    let coverage: Float
}

/// Finds whoever is in front of the camera: a person first, otherwise any foreground subject, such as a cat.
actor SubjectMasker {
    private let personRequest = VNGeneratePersonSegmentationRequest()
    private var looksForAnything = false
    private var emptyResults = 0
    private var personResults = 0
    private var framesSinceProbe = 0

    init() {
        personRequest.qualityLevel = .balanced
        personRequest.outputPixelFormat = kCVPixelFormatType_OneComponent8
    }

    func mask(in frame: Picture) throws -> SubjectMask? {
        let handler = VNImageRequestHandler(cvPixelBuffer: frame.pixels)
        guard looksForAnything else {
            let person = try person(with: handler)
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
            let person = try person(with: handler)
            personResults = person.coverage > 0.05 ? personResults + 1 : 0
            if personResults >= 2 {
                looksForAnything = false
                emptyResults = 0
                return person
            }
        }
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])
        guard let subjects = request.results?.first else { return nil }
        let mask = try Self.eightBit(subjects.generateMask(forInstances: subjects.allInstances))
        return SubjectMask(buffer: mask, coverage: Self.coverage(of: mask.pixels))
    }

    private func person(with handler: VNImageRequestHandler) throws -> SubjectMask {
        try handler.perform([personRequest])
        guard let pixels = personRequest.results?.first?.pixelBuffer else { throw RendererError.setup }
        return SubjectMask(buffer: Picture(pixels), coverage: Self.coverage(of: pixels))
    }

    /// Not every GPU can filter the 32-bit float masks that Vision returns here.
    private static func eightBit(_ mask: CVPixelBuffer) throws -> Picture {
        let width = CVPixelBufferGetWidth(mask), height = CVPixelBufferGetHeight(mask)
        let picture = try Picture(width: width, height: height, format: kCVPixelFormatType_OneComponent8), output = picture.pixels
        CVPixelBufferLockBaseAddress(mask, .readOnly)
        CVPixelBufferLockBaseAddress(output, [])
        defer {
            CVPixelBufferUnlockBaseAddress(output, [])
            CVPixelBufferUnlockBaseAddress(mask, .readOnly)
        }
        var from = vImage_Buffer(data: CVPixelBufferGetBaseAddress(mask), height: UInt(height), width: UInt(width), rowBytes: CVPixelBufferGetBytesPerRow(mask))
        var to = vImage_Buffer(data: CVPixelBufferGetBaseAddress(output), height: UInt(height), width: UInt(width), rowBytes: CVPixelBufferGetBytesPerRow(output))
        vImageConvert_PlanarFtoPlanar8(&from, &to, 1, 0, vImage_Flags(kvImageNoFlags))
        return picture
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
