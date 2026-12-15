//
//  Pictures.swift
//  Pictures
//
//  Created by Andrew Maier on 15.12.2026.
//

import Foundation

private final class Pictures {}

public extension Bundle {
    /// Pictures and fonts. The app and the camera on the Lock Screen share one copy.
    nonisolated static let pictures = Bundle(for: Pictures.self)
}
