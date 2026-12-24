import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private let permissions = PermissionsService(system: LivePermissionsSystem())
    private let overlay = OverlayController()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // With the icon hidden, opening the app would otherwise show nothing at all.
        if UserDefaults.standard.bool(forKey: SettingsKeys.hideMenuBarIcon) {
            showSettings()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func showSettings() {
        NSApp.mainMenu = MainMenu.make()
        let window = settingsWindow ?? makeSettingsWindow()
        settingsWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeSettingsWindow() -> NSWindow {
        let view = SettingsView(permissions: permissions) { [overlay] in overlay.preview() }
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = "Saidclean Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    func windowWillClose(_ notification: Notification) {
        // Dropping the hosting view stops the permission polling.
        settingsWindow?.contentViewController = nil
        settingsWindow = nil
    }
}
