import AppKit
import SwiftUI

public struct SaidcleanApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @AppStorage(SettingsKeys.hideMenuBarIcon) private var hideMenuBarIcon = false

    public init() {}

    public var body: some Scene {
        MenuBarExtra(isInserted: Binding(get: { !hideMenuBarIcon }, set: { hideMenuBarIcon = !$0 })) {
            Button("Settings…") { delegate.showSettings() }
                .keyboardShortcut(",")
            Divider()
            Button("Quit Saidclean") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        } label: {
            Image(nsImage: MenuBarIcon.image)
                .accessibilityLabel("Saidclean")
        }
        // A second scene: macOS quits an app whose only scene is a menu bar extra that gets removed.
        Settings { EmptyView() }
    }
}

enum MenuBarIcon {
    @MainActor static let image: NSImage = {
        // The fallback covers runs outside the .app bundle, such as `swift run`.
        let image = Bundle.main.image(forResource: "MenuBarIcon")
            ?? NSImage(systemSymbolName: "quote.closing", accessibilityDescription: "Saidclean")
            ?? NSImage()
        image.isTemplate = true
        return image
    }()
}
