//
//  PictureArea.swift
//  EmotionalCamera
//
//  Created by Andrew Maier on 15.12.2026.
//

import SwiftUI

/// Where the recorded frame is on the screen. The whole frame is always visible: what is seen is what is recorded.
nonisolated struct PictureArea: Equatable {
    /// In the coordinates of the whole screen.
    let frame: CGRect
    let screen: CGSize
    let insets: EdgeInsets

    init(safeSize: CGSize, insets: EdgeInsets) {
        self.insets = insets
        screen = CGSize(width: safeSize.width + insets.leading + insets.trailing, height: safeSize.height + insets.top + insets.bottom)
        let width = min(safeSize.width, screen.height / CGFloat(Renderer.height))
        let height = width * CGFloat(Renderer.height)
        // Below the status bar when there is room, otherwise higher. On iPhone Duo the status bar is at the side.
        frame = CGRect(x: insets.leading + (safeSize.width - width) / 2, y: min(insets.top, screen.height - height), width: width, height: height)
    }

    /// Space below the picture down to the safe area.
    var roomBelow: CGFloat { screen.height - frame.maxY - insets.bottom }
    /// Round corners look wrong when the picture fills the whole screen.
    var cornerRadius: CGFloat { screen.height - frame.height > 20 ? 28 : 0 }
}

extension View {
    func placed(in area: PictureArea) -> some View {
        frame(width: area.frame.width, height: area.frame.height)
            .position(x: area.frame.midX, y: area.frame.midY)
    }
}
