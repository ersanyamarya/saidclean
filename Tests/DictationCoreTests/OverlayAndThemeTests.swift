import AppKit
import Testing
@testable import DictationCore

@MainActor
struct OverlayTests {
    @Test func panelNeverTakesFocus() {
        let panel = OverlayPanel()
        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(panel.level == .statusBar)
        #expect(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        #expect(!panel.hidesOnDeactivate)
    }

    @Test func onlyConfirmationsDismissThemselves() {
        #expect(OverlayState.success("").autoDismissAfter != nil)
        #expect(OverlayState.fallback("").autoDismissAfter != nil)
        #expect(OverlayState.noSpeech.autoDismissAfter != nil)
        #expect(OverlayState.error("").autoDismissAfter == nil)
        #expect(OverlayState.processing.autoDismissAfter == nil)
    }
}

struct ThemeTests {
    @Test func accentMatchesTheBrandTokens() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let data = try Data(contentsOf: root.appending(path: "docs/brand/tokens.json"))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let colors = try #require(json["color"] as? [String: [String: String]])
        #expect(colors["light"]?["primary"] == String(format: "#%06X", Theme.accentLight))
        #expect(colors["dark"]?["primary"] == String(format: "#%06X", Theme.accentDark))
    }
}

@MainActor
struct MainMenuTests {
    @Test func hasTheEditShortcuts() {
        let keys = MainMenu.make().items.compactMap(\.submenu).flatMap(\.items).map(\.keyEquivalent)
        #expect(Set(["x", "c", "v", "a"]).isSubset(of: Set(keys)))
    }
}
