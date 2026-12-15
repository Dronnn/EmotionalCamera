//
//  PictureAreaTests.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI
import Testing
@testable import EmotionalCamera

struct PictureAreaTests {
    /// The whole recorded frame is visible on every phone.
    @Test(arguments: [(402.0, 778.0, 62.0, 34.0), (440, 860, 62, 34), (375, 647, 20, 0), (360, 696, 50, 34)])
    func wholeFrameFits(width: Double, height: Double, top: Double, bottom: Double) {
        let area = PictureArea(safeSize: CGSize(width: width, height: height), insets: EdgeInsets(top: top, leading: 0, bottom: bottom, trailing: 0))
        #expect(CGRect(x: 0, y: 0, width: width, height: height + top + bottom).insetBy(dx: -0.01, dy: -0.01).contains(area.frame))
        #expect(abs(area.frame.height / area.frame.width - 16.0 / 9) < 0.001)
        #expect(area.frame.width > width * 0.95)
    }

    /// The status bar of iPhone Duo is at the side: the picture and the controls share the space next to it.
    @Test func pictureStandsBesideTheStatusBar() {
        let area = PictureArea(safeSize: CGSize(width: 406, height: 678), insets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 60))
        #expect(abs(area.frame.midX - 203) < 0.001)
        #expect(area.frame.maxX <= 406)
    }
}
