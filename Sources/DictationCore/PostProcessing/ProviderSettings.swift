import Foundation

/// The raw values name Keychain items and settings, so they must never change.
enum ProviderKind: String, CaseIterable, Sendable {
    case onDevice = "apple"
    case ollama
    case openAICompatible = "openai"
    case anthropic

    var title: String {
        switch self {
        case .onDevice: "Apple on-device"
        case .ollama: "Ollama"
        case .openAICompatible: "OpenAI-compatible"
        case .anthropic: "Anthropic"
        }
    }

    var defaultBaseURL: String {
        switch self {
        case .onDevice: ""
        case .ollama: "http://localhost:11434"
        case .openAICompatible: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com"
        }
    }

    var defaultModel: String { self == .anthropic ? "claude-haiku-5-5" : "" }

    var baseURLKey: String { "provider.\(rawValue).baseURL" }
    var modelKey: String { "provider.\(rawValue).model" }
}

/// Builds the cleanup configuration from the saved settings. Dictation and Test Connection both use it.
final class ProviderSettings: Sendable {
    let onDevice = OnDeviceProcessor()
    let keychain = KeychainStore()
    private let client = ProviderHTTPClient()

    var catalog: ModelCatalog { ModelCatalog(keychain: keychain, client: client) }

    var kind: ProviderKind {
        UserDefaults.standard.string(forKey: SettingsKeys.provider).flatMap(ProviderKind.init) ?? .onDevice
    }

    var systemPrompt: String {
        let custom = UserDefaults.standard.string(forKey: SettingsKeys.cleanupPrompt)
        let saved = UserDefaults.standard.string(forKey: SettingsKeys.promptChoice)
        return CleanupPrompt.system(choice: .resolve(saved: saved, custom: custom), custom: custom)
    }

    func configuration() -> CleanupRunner.Configuration {
        let defaults = UserDefaults.standard
        let kind = kind
        let baseURL = defaults.string(forKey: kind.baseURLKey) ?? kind.defaultBaseURL
        let model = (defaults.string(forKey: kind.modelKey) ?? kind.defaultModel)
            .trimmingCharacters(in: .whitespaces)
        let processor: any TranscriptPostProcessor = switch kind {
        case .onDevice: onDevice
        case .ollama:
            OllamaProcessor(baseURL: baseURL, model: model, catalog: catalog, client: client)
        case .openAICompatible:
            OpenAICompatibleProcessor(baseURL: baseURL, model: model, keychain: keychain, client: client)
        case .anthropic:
            AnthropicProcessor(baseURL: baseURL, model: model, keychain: keychain, client: client)
        }
        return CleanupRunner.Configuration(
            processor: processor,
            providerName: kind.title,
            systemPrompt: systemPrompt,
            timeout: defaults.object(forKey: SettingsKeys.cleanupTimeout) as? Double ?? CleanupRunner.defaultTimeout
        )
    }

    func prewarm() {
        if kind == .onDevice { onDevice.prewarm(systemPrompt: systemPrompt) }
    }
}
