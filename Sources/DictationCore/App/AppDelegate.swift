import AppKit
import os
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var settingsWindow: NSWindow?
    private var onboardingWindow: NSWindow?
    private let permissions = PermissionsService(system: LivePermissionsSystem())
    private let overlay = OverlayController()
    private let speechAssets = SpeechAssetService()
    private(set) lazy var history = HistoryModel(store: HistoryStore {
        UserDefaults.standard.object(forKey: SettingsKeys.historyLimit) as? Int ?? HistoryStore.defaultLimit
    })
    private(set) lazy var dictation = DictationController(
        speech: SpeechService(),
        overlay: overlay,
        delivery: PasteService(keepsCopy: {
            UserDefaults.standard.object(forKey: SettingsKeys.leaveCopyOnClipboard) as? Bool ?? true
        }),
        cleaner: CleanupRunner(configuration: providers.configuration),
        history: history.store,
        workflow: { [providers] in providers.activeWorkflow($0) },
        selection: SelectionService()
    )
    private let providers = ProviderSettings()

    private(set) lazy var hotkeys = HotkeyService(
        registrar: CarbonHotkeyRegistrar(),
        onPress: { [weak self] in self?.hotkeyPressed($0) },
        onRelease: { [weak self] in self?.dictation.hotkeyReleased() }
    )
    private lazy var cancelHotkey = CancelHotkey(registrar: CarbonHotkeyRegistrar(signature: 0x53444C58)) { [weak self] in
        self?.dictation.cancel()
    }
    /// Of the shortcut that started the dictation, for Esc while it is held.
    private var heldModifiers: UInt32 = 0
    private let signposter = OSSignposter(subsystem: "com.sanyamarya.saidclean", category: "Latency")
    private let latencyLogger = Logger(subsystem: "com.sanyamarya.saidclean", category: "Latency")

    func applicationDidFinishLaunching(_ notification: Notification) {
        overlay.prepare()
        hotkeys.start()
        dictation.onStateChange = { [weak self] state in
            guard let self else { return }
            cancelHotkey.setActive(state == .listening || state == .processing, heldModifiers: heldModifiers)
        }
        Task { await speechAssets.prepare() }
        if !UserDefaults.standard.bool(forKey: SettingsKeys.onboardingDone) {
            showOnboarding()
        } else if UserDefaults.standard.bool(forKey: SettingsKeys.hideMenuBarIcon) {
            showSettings()
        }
    }

    private func hotkeyPressed(_ shortcut: Shortcut) {
        dictation.hotkeyMode = UserDefaults.standard.bool(forKey: SettingsKeys.holdToTalk) ? .holdToTalk : .toggle
        let wasListening = dictation.state == .listening
        let interval = signposter.beginInterval("HotkeyToOverlay")
        let start = ContinuousClock.now
        if !wasListening { heldModifiers = shortcut.hotkey?.modifiers ?? 0 }
        dictation.hotkeyPressed(shortcut)
        overlay.flush()
        signposter.endInterval("HotkeyToOverlay", interval)
        if !wasListening, dictation.state == .listening {
            providers.prewarm()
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

    func showOnboarding() {
        NSApp.mainMenu = MainMenu.make()
        let window = onboardingWindow ?? makeWindow(
            title: "Set Up Saidclean",
            content: OnboardingView(permissions: permissions, speechAssets: speechAssets, hotkeys: hotkeys) { [weak self] in
                self?.onboardingWindow?.close()
            }
        )
        onboardingWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
    }

    private func makeWindow(title: String, content: some View) -> NSWindow {
        let window = EditingWindow(contentViewController: NSHostingController(rootView: content))
        window.title = title
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        return window
    }

    private func makeSettingsWindow() -> NSWindow {
        let view = SettingsView(permissions: permissions, speechAssets: speechAssets, hotkeys: hotkeys, providers: providers, history: history, showOnboarding: { [weak self] in
            self?.showOnboarding()
        }) { [overlay] in
            overlay.preview()
        }
        return makeWindow(title: "Saidclean Settings", content: view)
    }

    func windowWillClose(_ notification: Notification) {
        // Dropping the hosting view stops the permission polling.
        let window = notification.object as? NSWindow
        window?.contentViewController = nil
        if window === settingsWindow { settingsWindow = nil }
        if window === onboardingWindow {
            onboardingWindow = nil
            // Closing counts as skipping: it can be reopened from Settings.
            UserDefaults.standard.set(true, forKey: SettingsKeys.onboardingDone)
        }
    }
}
