import Foundation

enum ProviderURL {
    /// Appends `/v1/<path>` to a base URL given with or without a trailing slash or `/v1`.
    static func endpoint(_ base: String, _ path: String) throws -> URL {
        var trimmed = base.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if trimmed.lowercased().hasSuffix("/v1") { trimmed.removeLast(3) }
        guard let url = URL(string: "\(trimmed)/v1/\(path)"), url.host() != nil,
              ["http", "https"].contains(url.scheme?.lowercased())
        else { throw CleanupError(message: "Enter a base URL such as https://api.openai.com/v1.") }
        return url
    }
}

struct ChatMessage: Codable, Equatable {
    let role: String
    let content: String
}

/// OpenAI, Ollama, LM Studio, OpenRouter, vLLM and anything else with a chat completions endpoint.
struct OpenAICompatibleProcessor: TranscriptPostProcessor, TextModel {
    struct Request: Encodable {
        let model: String
        let messages: [ChatMessage]
    }

    private struct Reply: Decodable {
        struct Choice: Decodable {
            struct Message: Decodable { let content: String? }
            let message: Message
        }
        let choices: [Choice]
    }

    let baseURL: String
    let model: String
    let keychain: KeychainStore
    let client: ProviderHTTPClient
    /// Off for servers that take no key, so a saved one is never sent to them.
    var usesKey = true

    func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String {
        try await reply(to: CleanupPrompt.request(for: rawTranscript), instructions: systemPrompt, timeout: timeout)
    }

    func reply(to message: String, instructions: String, timeout: TimeInterval) async throws -> String {
        guard !model.isEmpty else { throw CleanupError(message: "Enter a model name in Settings → Provider.") }
        let url = try ProviderURL.endpoint(baseURL, "chat/completions")
        // No temperature: some models reject anything but their default.
        let body = Request(model: model, messages: [
            ChatMessage(role: "system", content: instructions),
            ChatMessage(role: "user", content: message),
        ])
        let key = usesKey ? try keychain.key(provider: ProviderKind.openAICompatible.rawValue) : nil
        let reply: Reply = try await client.post(body, to: url, key: key, in: .bearer, timeout: timeout)
        guard let text = reply.choices.first?.message.content else { throw ProviderHTTPClient.malformedReply }
        return CleanupPrompt.unwrap(text)
    }
}
