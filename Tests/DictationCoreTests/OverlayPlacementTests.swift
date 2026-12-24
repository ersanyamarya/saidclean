import Foundation
import Testing
@testable import DictationCore

struct OverlayPlacementTests {
    private let size = CGSize(width: 420, height: 180)
    private let screens = [
        OverlayPlacement.Screen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                visible: CGRect(x: 0, y: 70, width: 1440, height: 805)),
        // To the left of the main screen, and higher.
        OverlayPlacement.Screen(frame: CGRect(x: -1920, y: 200, width: 1920, height: 1080),
                                visible: CGRect(x: -1920, y: 200, width: 1920, height: 1055)),
    ]

    private func origin(_ pointer: CGPoint, _ position: OverlayPosition) -> CGPoint? {
        OverlayPlacement.origin(size: size, pointer: pointer, screens: screens, position: position)
    }

    @Test func bottomCentreOfThePointersScreen() {
        #expect(origin(CGPoint(x: 100, y: 500), .bottomCenter) == CGPoint(x: 510, y: 110))
        #expect(origin(CGPoint(x: -500, y: 900), .bottomCenter) == CGPoint(x: -1170, y: 240))
    }

    @Test func nearThePointerStaysOnScreen() {
        #expect(origin(CGPoint(x: 700, y: 400), .nearPointer) == CGPoint(x: 490, y: 420))
        #expect(origin(CGPoint(x: 1440, y: 900), .nearPointer) == CGPoint(x: 1020, y: 695))
        #expect(origin(CGPoint(x: -1920, y: 200), .nearPointer) == CGPoint(x: -1920, y: 220))
    }

    @Test func theNotchIslandIsFlushWithTheTopCentre() {
        #expect(origin(CGPoint(x: 100, y: 500), .notch) == CGPoint(x: 510, y: 720))
        #expect(origin(CGPoint(x: -500, y: 900), .notch) == CGPoint(x: -1170, y: 1100))
    }

    @Test func theIslandLeavesRoomBesideTheNotch() {
        let notched = IslandMetrics(notchWidth: 185, barHeight: 32)
        #expect(notched.compactWidth == 405)
        #expect(notched.expandedWidth == 435)
        #expect(IslandMetrics(notchWidth: 0, barHeight: 32).compactWidth == 320)
    }

    @Test func pointerOffEveryScreenUsesTheFirst() {
        #expect(origin(CGPoint(x: 9000, y: 9000), .bottomCenter) == CGPoint(x: 510, y: 110))
    }
}
