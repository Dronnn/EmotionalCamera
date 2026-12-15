//
//  PlacementTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import CoreGraphics
import simd
import Testing
@testable import EmotionalCamera

struct PlacementTests {
    private let start = Placement(center: [0.5, 0.9], width: 0.4)

    private func move(_ placement: Placement, by translation: SIMD2<Float> = .zero, scale: Float = 1, angle: Float = 0, around anchor: SIMD2<Float>? = nil) -> Placement {
        placement.moved(by: translation, scaledBy: scale, rotatedBy: angle, around: anchor ?? placement.center, widths: 0.1...1.2, height: Renderer.height)
    }

    @Test func movesTurnsAndScalesInOneStep() {
        let result = move(start, by: [0.1, -0.2], scale: 1.5, angle: 0.3)
        #expect(distance(result.center, [0.6, 0.7]) < 0.0001)
        #expect(abs(result.width - 0.6) < 0.0001)
        #expect(abs(result.rotation - 0.3) < 0.0001)
    }

    @Test func staysUnderTheFingers() {
        let finger = SIMD2<Float>(0.6, 1.0)
        let result = move(start, scale: 2, angle: .pi / 2, around: finger)
        // The offset from the finger doubles and turns by a quarter.
        #expect(distance(result.center, finger + [0.2, -0.2]) < 0.0001)
    }

    @Test func sizeAndPositionHaveLimits() {
        #expect(move(start, scale: 100).width == 1.2)
        #expect(move(start, scale: 0.001).width == 0.1)
        #expect(move(start, by: [5, 5]).center == [1, Renderer.height])
        #expect(move(start, by: [-5, -5]).center == [0, 0])
    }

    @Test func hitTestFollowsTheTilt() {
        var placement = Placement(center: [0.5, 0.9], width: 0.6)
        let point = SIMD2<Float>(0.5, 1.15)
        #expect(!placement.contains(point, aspect: 0.3))
        placement.rotation = .pi / 2
        #expect(placement.contains(point, aspect: 0.3))
    }

    /// A new window keeps a gap to the edges of the screen. Afterwards it may be moved anywhere.
    @Test(arguments: [CGSize(width: 375, height: 812), CGSize(width: 402, height: 874), CGSize(width: 440, height: 956)])
    func newWindowHasAMargin(size: CGSize) {
        let geometry = FrameGeometry(size: size), start = SelfieWindow.start
        let half = SIMD2(start.width, start.width * SelfieWindow.aspect) / 2
        let topLeft = geometry.screen(start.center - half), bottomRight = geometry.screen(start.center + half)
        #expect(topLeft.x >= 16)
        #expect(bottomRight.x <= size.width - 16)
        // Below the buttons at the top, above the shutter.
        #expect(topLeft.y >= 120)
        #expect(bottomRight.y <= size.height - 260)
    }

    @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 375, height: 667)])
    func screenAndFramePointsMatch(size: CGSize) {
        let geometry = FrameGeometry(size: size)
        let point = SIMD2<Float>(0.3, 0.7), back = geometry.frame(geometry.screen(point))
        #expect(distance(point, back) < 0.0001)
        let middle = geometry.frame(CGPoint(x: size.width / 2, y: size.height / 2))
        #expect(distance(middle, [0.5, Renderer.height / 2]) < 0.0001)
    }
}
