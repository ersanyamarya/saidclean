import AppKit
import SwiftUI
import Testing
@testable import DictationCore

/// Screenshots and the dictation video, from the real views with made-up data. Off unless `stack-capture` starts it;
/// run it with `scripts/make-readme-images.sh`. It reads no real history, settings or words. See capture.yaml.
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["CAPTURE_PLAN_FILE"] != nil))
struct CaptureHarnessTests {
    @Test func capture() async {
        await CaptureHarness.run(SaidcleanDemo())
    }
}

@MainActor
private final class SaidcleanDemo: CaptureDemo {
    let actions = ["listen", "process", "paste", "dismiss"]
    private let island = OverlayModel()
    private let metrics = IslandMetrics(notchWidth: 185, barHeight: 32)
    private var speaking: Task<Void, Never>?

    init() {
        // The registration domain lives in memory only, so nothing is saved.
        UserDefaults.standard.register(defaults: [
            SettingsKeys.provider: ProviderKind.onDevice.rawValue,
            SettingsKeys.customWords: ["Saidclean", "Grafana", "PostgreSQL", "Anneliese Kowalczyk", "Tromsø"],
        ])
    }

    func window(_ name: String, size: CGSize?, stateDirectory: URL) async throws -> NSWindow? {
        speaking?.cancel()
        switch name {
        case "words", "workflows", "history":
            return window(try await settings(stateDirectory), title: "Saidclean Settings")
        case "menu":
            let history = try await history(stateDirectory)
            let dictation = DictationController(speech: NoSpeech(), overlay: OverlayController())
            return window(MenuPanel(dictation: dictation, history: history, shortcut: "⌥Space", openSettings: {}), title: nil)
        case "overlay-listening":
            return overlay(.listening(transcript: Self.spoken, levels: Self.levels(at: 0)))
        case "overlay-processing":
            return overlay(.processing)
        case "overlay-pasted":
            return overlay(.success(DeliveryResult.pasted.message))
        case "stage":
            // The island closed, at the top of a plain screen: where a dictation starts.
            island.state = .processing
            island.isExpanded = false
            island.island = metrics
            let view = IslandView(model: island, metrics: metrics, dismiss: {})
                .frame(width: 460, height: 100)
                .frame(width: size?.width, height: size?.height, alignment: .top)
                .background(LinearGradient(colors: [.indigo, .black], startPoint: .top, endPoint: .bottom))
            let window = window(view, title: nil)
            window.styleMask = [.borderless]
            window.hasShadow = false
            return window
        default:
            return nil
        }
    }

    func didShow(_ name: String, window: NSWindow) async throws {
        guard let tab = ["words": 2, "workflows": 4, "history": 5][name] else { return }
        try await Task.sleep(for: .milliseconds(400))
        let tabs = try #require(window.contentView?.firstSubview(NSTabView.self))
        tabs.selectTabViewItem(at: tab)
    }

    func perform(_ action: String) async throws {
        speaking?.cancel()
        switch action {
        case "listen":
            island.state = .listening(transcript: "", levels: Self.levels(at: 0))
            island.isExpanded = true
            speaking = Task { [island] in
                let words = Self.spoken.split(separator: " ")
                for tick in 1... {
                    try? await Task.sleep(for: .milliseconds(100))
                    if Task.isCancelled { return }
                    let said = words.prefix(tick / 3).joined(separator: " ")
                    island.state = .listening(transcript: said, levels: Self.levels(at: tick))
                }
            }
        case "process": island.state = .processing
        case "paste": island.state = .success(DeliveryResult.pasted.message)
        default: island.isExpanded = false
        }
    }

    private func settings(_ stateDirectory: URL) async throws -> SettingsView {
        let speechAssets = SpeechAssetService(system: ReadyAssets())
        await speechAssets.prepare()
        return SettingsView(
            permissions: PermissionsService(system: Granted()), speechAssets: speechAssets,
            hotkeys: HotkeyService(registrar: NoRegistrar(), onPress: { _ in }, onRelease: {}),
            providers: ProviderSettings(), history: try await history(stateDirectory), showOnboarding: {}, previewOverlay: {}
        )
    }

    private func history(_ stateDirectory: URL) async throws -> HistoryModel {
        let store = HistoryStore(directory: stateDirectory)
        for entry in Self.samples.reversed() { try await store.save(entry) }
        let history = HistoryModel(store: store)
        await history.reload()
        return history
    }

    private func overlay(_ state: OverlayState) -> NSWindow {
        let model = OverlayModel()
        model.state = state
        model.island = metrics
        model.isExpanded = true
        let window = window(IslandView(model: model, metrics: metrics, dismiss: {}).frame(width: 460, height: 100), title: nil)
        window.styleMask = [.borderless]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        return window
    }

    private func window(_ view: some View, title: String?) -> NSWindow {
        let host = NSHostingController(rootView: view)
        // Without a title bar the content fills the window.
        if title == nil { host.safeAreaRegions = [] }
        let window = CaptureWindow(contentViewController: host)
        window.styleMask = title == nil ? [.titled, .fullSizeContentView] : [.titled, .closable, .miniaturizable]
        window.title = title ?? ""
        if title == nil {
            window.titlebarAppearsTransparent = true
            [.closeButton, .miniaturizeButton, .zoomButton].forEach { window.standardWindowButton($0)?.isHidden = true }
        }
        return window
    }

    private static let spoken = "hey Anneliese um the invoice is due on the fifth no sorry the fifteenth can you check it"

    private static func levels(at tick: Int) -> [Float] {
        (tick..<tick + 40).map { Float(0.25 + 0.7 * abs(sin(Double($0) * 0.9) * cos(Double($0) * 0.37))) }
    }

    /// The cleaned texts are what the on-device model returned for these sentences.
    private static let samples: [HistoryEntry] = [
        sample(spoken, "Hey Anneliese, the invoice is due on the fifteenth. Can you check it?", 14, 32),
        sample("the Grafana dashboard is uh showing the wrong time zone can you can you fix it before the demo", "The Grafana dashboard is showing the wrong time zone. Can you fix it before the demo?", 11, 5),
        sample("thanks for the quick reply I mean the detailed reply it it helped a lot", "Thanks for the detailed reply, it helped a lot.", 9, 48),
        sample("remind me to uh book the train to Tromsø", "Remind me to book the train to Tromsø.", 9, 12),
    ]

    /// Yesterday, so that the history never looks old and no entry is in the future.
    private static func sample(_ raw: String, _ clean: String, _ hour: Int, _ minute: Int) -> HistoryEntry {
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let date = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: yesterday)!
        return HistoryEntry(id: UUID(), timestamp: date, rawTranscript: raw, cleanedTranscript: clean, providerName: "Apple on-device")
    }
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
