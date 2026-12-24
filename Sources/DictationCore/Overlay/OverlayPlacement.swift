import Foundation

enum OverlayPosition: String, CaseIterable, Sendable {
    case notch, bottomCenter, nearPointer

    static var current: OverlayPosition {
        UserDefaults.standard.string(forKey: SettingsKeys.overlayPosition).flatMap(OverlayPosition.init) ?? .notch
    }

    var title: String {
        switch self {
        case .notch: "Notch"
        case .bottomCenter: "Bottom of the screen"
        case .nearPointer: "Near the pointer"
        }
    }
}

enum OverlayPlacement {
    struct Screen {
        let frame: CGRect
        /// The part not covered by the menu bar or Dock.
        let visible: CGRect
        /// Zero on a screen without a notch.
        var notchWidth: CGFloat = 0
        var barHeight: CGFloat = 32
    }

    /// The screen holding the pointer. `contains` excludes the top and right edges, where the pointer can rest.
    static func screen(for pointer: CGPoint, in screens: [Screen]) -> Screen? {
        screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(pointer) } ?? screens.first
    }

    /// The panel's bottom-left corner, on the screen holding the pointer and inside its visible area.
    static func origin(size: CGSize, pointer: CGPoint, screens: [Screen], position: OverlayPosition) -> CGPoint? {
        guard let screen = screen(for: pointer, in: screens) else { return nil }
        let area = screen.visible
        // Flush with the very top, over the menu bar.
        if position == .notch {
            return CGPoint(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height)
        }
        let wanted = switch position {
        case .notch: CGPoint.zero
        case .bottomCenter: CGPoint(x: area.midX - size.width / 2, y: area.minY + 40)
        case .nearPointer: CGPoint(x: pointer.x - size.width / 2, y: pointer.y + 20)
        }
        return CGPoint(
            x: min(max(wanted.x, area.minX), max(area.maxX - size.width, area.minX)),
            y: min(max(wanted.y, area.minY), max(area.maxY - size.height, area.minY))
        )
    }
}
