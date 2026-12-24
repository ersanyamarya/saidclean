import AppKit
import os
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private let permissions = PermissionsService(system: LivePermissionsSystem())
    private let overlay = OverlayController()
    private let speechAssets = SpeechAssetService()
    private lazy var dictation = DictationController(
        speech: SpeechService(),
        overlay: overlay,
        delivery: PasteService(keepsCopy: {
            UserDefaults.standard.object(forKey: SettingsKeys.leaveCopyOnClipboard) as? Bool ?? true
        }),
        cleaner: CleanupRunner { [onDevice] in
            let timeout = UserDefaults.standard.object(forKey: SettingsKeys.cleanupTimeout) as? Double
            return CleanupRunner.Configuration(
                processor: onDevice,
                providerName: "Apple on-device",
                systemPrompt: AppDelegate.systemPrompt,
                timeout: timeout ?? CleanupRunner.defaultTimeout
            )
        }
    )
    private let onDevice = OnDeviceProcessor()

    private nonisolated static var systemPrompt: String {
        CleanupPrompt.system(custom: UserDefaults.standard.string(forKey: SettingsKeys.cleanupPrompt))
    }

    private lazy var hotkeys = HotkeyService(
        registrar: CarbonHotkeyRegistrar(),
        onPress: { [weak self] in self?.hotkeyPressed() },
        onRelease: { [weak self] in self?.dictation.hotkeyReleased() }
    )
    private let signposter = OSSignposter(subsystem: "com.sanyamarya.saidclean", category: "Latency")
    private let latencyLogger = Logger(subsystem: "com.sanyamarya.saidclean", category: "Latency")

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay.prepare()
        hotkeys.start()
        Task { await speechAssets.prepare() }
        // With the icon hidden, opening the app would otherwise show nothing at all.
        if UserDefaults.standard.bool(forKey: SettingsKeys.hideMenuBarIcon) {
            showSettings()
        }
    }

    private func hotkeyPressed() {
        dictation.hotkeyMode = UserDefaults.standard.bool(forKey: SettingsKeys.holdToTalk) ? .holdToTalk : .toggle
        let wasListening = dictation.state == .listening
        let interval = signposter.beginInterval("HotkeyToOverlay")
        let start = ContinuousClock.now
        dictation.hotkeyPressed()
        overlay.flush()
        signposter.endInterval("HotkeyToOverlay", interval)
        if !wasListening, dictation.state == .listening {
            onDevice.prewarm(systemPrompt: Self.systemPrompt)
            let milliseconds = (ContinuousClock.now - start) / .milliseconds(1)
            latencyLogger.notice("Overlay shown in \(milliseconds, format: .fixed(precision: 1), privacy: .public) ms")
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
        let view = SettingsView(permissions: permissions, speechAssets: speechAssets, hotkeys: hotkeys) { [overlay] in
            overlay.preview()
        }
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
