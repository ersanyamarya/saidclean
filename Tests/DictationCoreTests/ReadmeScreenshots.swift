import AppKit
import SwiftUI
import Testing
@testable import DictationCore

/// Renders the README screenshots from the real views with sample data. Off unless `SCREENSHOTS_DIR` is set;
/// run it with `scripts/make-readme-images.sh`. It reads no real history, settings or words.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["SCREENSHOTS_DIR"] != nil))
struct ReadmeScreenshots {
    private let output = URL(filePath: ProcessInfo.processInfo.environment["SCREENSHOTS_DIR"] ?? "/dev/null")

    @Test func capture() async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        // The registration domain lives in memory only, so nothing is saved.
        UserDefaults.standard.register(defaults: [
            SettingsKeys.provider: ProviderKind.onDevice.rawValue,
            SettingsKeys.customWords: ["Saidclean", "Grafana", "PostgreSQL", "Anneliese Kowalczyk", "Tromsø"],
        ])
        let folder = FileManager.default.temporaryDirectory.appending(path: "saidclean-shots-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(directory: folder)
        for entry in Self.samples.reversed() { try await store.save(entry) }
        let history = HistoryModel(store: store)
        await history.reload()
        let speechAssets = SpeechAssetService(system: ReadyAssets())
        await speechAssets.prepare()
        let hotkeys = HotkeyService(registrar: NoRegistrar(), onPress: { _ in }, onRelease: {})
        let dictation = DictationController(speech: NoSpeech(), overlay: OverlayController())

        for (suffix, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (tab, name) in [(2, "words"), (4, "workflows"), (5, "history")] {
                let view = SettingsView(
                    permissions: PermissionsService(system: Granted()), speechAssets: speechAssets, hotkeys: hotkeys,
                    providers: ProviderSettings(), history: history, showOnboarding: {}, previewOverlay: {}
                )
                try await shoot(view, title: "Saidclean Settings", appearance, tab: tab, "\(name)-\(suffix)")
            }
            let panel = MenuPanel(dictation: dictation, history: history, shortcut: "⌥Space", openSettings: {})
            try await shoot(panel, title: nil, appearance, "menu-\(suffix)")
        }

        let levels = (0..<40).map { Float(0.25 + 0.7 * abs(sin(Double($0) * 0.9) * cos(Double($0) * 0.37))) }
        let states: [(String, OverlayState)] = [
            ("listening", .listening(transcript: Self.spoken, levels: levels)),
            ("processing", .processing),
            ("pasted", .success(DeliveryResult.pasted.message)),
        ]
        for (name, state) in states {
            let model = OverlayModel()
            let metrics = IslandMetrics(notchWidth: 185, barHeight: 32)
            model.state = state
            model.island = metrics
            model.isExpanded = true
            let island = IslandView(model: model, metrics: metrics, dismiss: {}).frame(width: 460, height: 100)
            try await shoot(island, title: nil, .darkAqua, clear: true, "overlay-\(name)")
        }
    }

    private static let spoken = "hey Anneliese um the invoice is due on the fifth no sorry the fifteenth can you check it"

    /// The cleaned texts are what the on-device model returned for these sentences.
    private static let samples: [HistoryEntry] = [
        sample(spoken, "Hey Anneliese, the invoice is due on the fifteenth. Can you check it?", 14, 32),
        sample("the Grafana dashboard is uh showing the wrong time zone can you can you fix it before the demo", "The Grafana dashboard is showing the wrong time zone. Can you fix it before the demo?", 11, 5),
        sample("thanks for the quick reply I mean the detailed reply it it helped a lot", "Thanks for the detailed reply, it helped a lot.", 9, 48),
        sample("remind me to uh book the train to Tromsø", "Remind me to book the train to Tromsø.", 9, 12),
    ]

    private static func sample(_ raw: String, _ clean: String, _ hour: Int, _ minute: Int) -> HistoryEntry {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: hour, minute: minute))!
        return HistoryEntry(id: UUID(), timestamp: date, rawTranscript: raw, cleanedTranscript: clean, providerName: "Apple on-device")
    }

    private func shoot(
        _ view: some View, title: String?, _ appearance: NSAppearance.Name, tab: Int? = nil, clear: Bool = false, _ name: String
    ) async throws {
        let host = NSHostingController(rootView: view)
        // Without a title bar the content fills the window.
        if title == nil { host.safeAreaRegions = [] }
        let window = ActiveLookingWindow(contentViewController: host)
        window.styleMask = title == nil ? [.titled, .fullSizeContentView] : [.titled, .closable, .miniaturizable]
        window.title = title ?? ""
        if title == nil {
            window.titlebarAppearsTransparent = true
            [.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = true }
        }
        if clear {
            window.styleMask = [.borderless]
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
        }
        window.appearance = NSAppearance(named: appearance)
        window.isReleasedWhenClosed = false
        window.center()
        window.orderFrontRegardless()
        defer { window.close() }
        try await Task.sleep(for: .milliseconds(400))
        if let tab {
            let tabs = try #require(window.contentView?.firstSubview(NSTabView.self))
            tabs.selectTabViewItem(at: tab)
        }
        try await Task.sleep(for: .milliseconds(800))
        let image = try #require(Self.image(of: window))
        let png = try #require(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]))
        try png.write(to: output.appending(path: "\(name).png"))
    }

    /// The window server's own rendering of one of our windows, which needs no Screen Recording permission.
    /// The function is gone from the SDK but not from the system.
    private static func image(of window: NSWindow) -> CGImage? {
        typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage") else { return nil }
        let onlyThisWindow: UInt32 = 1 << 3
        let bestResolution: UInt32 = 1 << 3
        return unsafeBitCast(symbol, to: Capture.self)(.null, onlyThisWindow, UInt32(window.windowNumber), bestResolution)?
            .takeRetainedValue()
    }
}

/// Draws as the front window without taking focus from whatever you are doing.
private final class ActiveLookingWindow: NSWindow {
    override var isKeyWindow: Bool { true }
    override var isMainWindow: Bool { true }
    @objc(_hasActiveAppearance) func looksActive() -> Bool { true }
    @objc(_hasKeyAppearance) func looksKey() -> Bool { true }
    @objc(hasKeyAppearance) func looksKeyToo() -> Bool { true }
}

private extension NSView {
    func firstSubview<T: NSView>(_ type: T.Type) -> T? {
        if let match = self as? T { return match }
        return subviews.lazy.compactMap { $0.firstSubview(type) }.first
    }
}

private struct ReadyAssets: SpeechAssetSystem {
    func check() async -> SpeechAssetCheck { .installed }
    func download(progress: @escaping @Sendable (Double) -> Void) async throws {}
}

@MainActor
private final class Granted: PermissionsSystem {
    func status(of kind: PermissionKind) -> PermissionStatus { .granted }
    func request(_ kind: PermissionKind) async {}
    func open(_ url: URL) {}
}

@MainActor
private final class NoRegistrar: HotkeyRegistering {
    var onEvent: ((_ handle: Int, _ pressed: Bool) -> Void)?
    func register(_ hotkey: Hotkey) throws -> Int { 0 }
    func unregister(_ handle: Int) {}
}

@MainActor
private struct NoSpeech: SpeechTranscribing {
    func startSession() -> any SpeechSession { fatalError("Screenshots never dictate") }
}
