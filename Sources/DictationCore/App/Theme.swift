import AppKit
import SwiftUI

/// Brand accent from `docs/brand/tokens.json`. Text keeps the system colors.
enum Theme {
    static let accentLight: UInt32 = 0xC22F1E
    static let accentDark: UInt32 = 0xFF7A68

    static let accent = Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(hex: isDark ? accentDark : accentLight)
    })
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}
