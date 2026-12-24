import Foundation
import Observation
import Speech

enum SpeechAssetState: Equatable, Sendable {
    case checking
    case unsupportedDevice
    case unsupportedLanguage(String)
    case downloading(Double)
    case ready
    case failed(String)

    var label: String {
        switch self {
        case .checking: "Checking…"
        case .unsupportedDevice: "This Mac does not support on-device speech recognition."
        case let .unsupportedLanguage(name): "Speech recognition does not support \(name)."
        case .downloading: "Downloading from Apple…"
        case .ready: "Ready"
        case let .failed(message): "Download failed: \(message)"
        }
    }
}

enum SpeechAssetCheck: Sendable {
    case unsupportedDevice, unsupportedLanguage, installed, needsDownload
}

protocol SpeechAssetSystem: Sendable {
    func check() async -> SpeechAssetCheck
    func download(progress: @escaping @Sendable (Double) -> Void) async throws
}

@MainActor
@Observable
final class SpeechAssetService {
    private(set) var state: SpeechAssetState = .checking
    @ObservationIgnored private let system: any SpeechAssetSystem
    @ObservationIgnored private var isPreparing = false

    init(system: any SpeechAssetSystem = LiveSpeechAssetSystem()) {
        self.system = system
    }

    /// Checks the speech files for the Mac's language and downloads them if needed. Safe to call again to retry.
    func prepare() async {
        guard !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }

        state = .checking
        switch await system.check() {
        case .unsupportedDevice: state = .unsupportedDevice
        case .unsupportedLanguage:
            let code = SpeechLocale.preferred.identifier
            state = .unsupportedLanguage(Locale.current.localizedString(forIdentifier: code) ?? code)
        case .installed: state = .ready
        case .needsDownload:
            state = .downloading(0)
            do {
                try await system.download { [weak self] fraction in
                    Task { @MainActor in
                        if case .downloading = self?.state { self?.state = .downloading(fraction) }
                    }
                }
                state = await system.check() == .installed ? .ready : .failed("The files are still not installed.")
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }
}

struct LiveSpeechAssetSystem: SpeechAssetSystem {
    private func transcriber() async -> SpeechTranscriber? {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: SpeechLocale.preferred) else { return nil }
        return SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
    }

    /// The dictation engine has its own files, needed only once there are custom words.
    private func modules(_ transcriber: SpeechTranscriber) async -> [any SpeechModule] {
        guard !CustomWords.load().isEmpty, let dictation = await AppleSpeechRecognizer.dictationTranscriber()
        else { return [transcriber] }
        return [transcriber, dictation]
    }

    func check() async -> SpeechAssetCheck {
        guard SpeechTranscriber.isAvailable else { return .unsupportedDevice }
        guard let transcriber = await transcriber() else { return .unsupportedLanguage }
        return await AssetInventory.status(forModules: modules(transcriber)) == .installed ? .installed : .needsDownload
    }

    func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        guard let transcriber = await transcriber(),
              let request = try await AssetInventory.assetInstallationRequest(supporting: modules(transcriber))
        else { return }
        let observation = request.progress.observe(\.fractionCompleted) { value, _ in progress(value.fractionCompleted) }
        defer { observation.invalidate() }
        try await request.downloadAndInstall()
    }
}
