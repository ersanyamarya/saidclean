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
        let kind = kind
        return CleanupRunner.Configuration(
            processor: model(for: kind),
            providerName: kind.title,
            systemPrompt: systemPrompt,
            timeout: UserDefaults.standard.object(forKey: SettingsKeys.cleanupTimeout) as? Double
                ?? CleanupRunner.defaultTimeout
        )
    }

    /// The workflow for a shortcut's choice, or nil for none.
    func activeWorkflow(_ choice: WorkflowChoice = .followMode) -> ActiveWorkflow? {
        let defaults = UserDefaults.standard
        let mode: String? = switch choice {
        case .followMode: defaults.string(forKey: SettingsKeys.workflowMode)
        case .off: nil
        case let .workflow(id): id.uuidString
        }
        let workflows = Workflow.decode(defaults.data(forKey: SettingsKeys.workflows) ?? Data())
        guard let workflow = workflows.first(where: { $0.id.uuidString == mode }) else { return nil }
        let chosen = workflow.model.trimmingCharacters(in: .whitespaces)
        let configuration = CleanupRunner.Configuration(
            processor: WorkflowProcessor(model: model(for: workflow.kind, named: chosen.isEmpty ? nil : chosen)),
            providerName: workflow.kind.title,
            systemPrompt: workflow.prompt,
            timeout: Workflow.timeout
        )
        return ActiveWorkflow(name: workflow.name) { text in
            await CleanupRunner { configuration }.clean(text)
        }
    }

    /// The server address and API key are the ones saved for the provider. `name` overrides its saved model.
    private func model(for kind: ProviderKind, named name: String? = nil) -> any TranscriptPostProcessor & TextModel {
        let defaults = UserDefaults.standard
        let baseURL = defaults.string(forKey: kind.baseURLKey) ?? kind.defaultBaseURL
        let model = (name ?? defaults.string(forKey: kind.modelKey) ?? kind.defaultModel)
            .trimmingCharacters(in: .whitespaces)
        return switch kind {
        case .onDevice: onDevice
        case .ollama:
            OllamaProcessor(baseURL: baseURL, model: model, catalog: catalog, client: client)
        case .openAICompatible:
            OpenAICompatibleProcessor(baseURL: baseURL, model: model, keychain: keychain, client: client)
        case .anthropic:
            AnthropicProcessor(baseURL: baseURL, model: model, keychain: keychain, client: client)
        }
    }

    func prewarm() {
        if kind == .onDevice { onDevice.prewarm(systemPrompt: systemPrompt) }
    }
}
