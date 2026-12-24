import Foundation

/// A local Ollama server, through its OpenAI-compatible endpoint. No key.
struct OllamaProcessor: TranscriptPostProcessor, TextModel {
    static let notRunning = "Ollama is not reachable. Start it with: ollama serve"

    let baseURL: String
    let model: String
    let catalog: ModelCatalog
    let client: ProviderHTTPClient

    /// Embedding models cannot edit text.
    static func usable(_ models: [String]) -> [String] {
        models.filter { !$0.localizedCaseInsensitiveContains("embed") }
    }

    func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String {
        try await server(timeout: timeout)
            .clean(rawTranscript: rawTranscript, systemPrompt: systemPrompt, timeout: timeout)
    }

    func reply(to message: String, instructions: String, timeout: TimeInterval) async throws -> String {
        try await server(timeout: timeout).reply(to: message, instructions: instructions, timeout: timeout)
    }

    private func server(timeout: TimeInterval) async throws -> OpenAICompatibleProcessor {
        // Chosen from the menu before Settings was ever opened: use what is installed.
        var chosen = model
        if chosen.isEmpty {
            let installed = Self.usable(try await catalog.models(for: .ollama, baseURL: baseURL))
            guard let first = installed.first else {
                throw CleanupError(message: "Ollama has no models. Run: ollama pull llama3.2")
            }
            chosen = first
        }
        return OpenAICompatibleProcessor(
            baseURL: baseURL, model: chosen, keychain: catalog.keychain, client: client, usesKey: false
        )
    }
}
