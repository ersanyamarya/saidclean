import Foundation

/// The Anthropic Messages API.
struct AnthropicProcessor: TranscriptPostProcessor, TextModel {
    static let apiVersion = "2023-06-01"

    struct Request: Encodable {
        let model: String
        let maxTokens: Int
        let system: String
        let messages: [ChatMessage]

        enum CodingKeys: String, CodingKey {
            case model, system, messages
            case maxTokens = "max_tokens"
        }
    }

    private struct Reply: Decodable {
        struct Block: Decodable {
            let type: String
            let text: String?
        }
        let content: [Block]
        let stopReason: String?

        enum CodingKeys: String, CodingKey {
            case content
            case stopReason = "stop_reason"
        }
    }

    let baseURL: String
    let model: String
    let keychain: KeychainStore
    let client: ProviderHTTPClient

    func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String {
        try await reply(to: CleanupPrompt.request(for: rawTranscript), instructions: systemPrompt, timeout: timeout)
    }

    func reply(to message: String, instructions: String, timeout: TimeInterval) async throws -> String {
        guard !model.isEmpty else { throw CleanupError(message: "Enter a model name in Settings → Provider.") }
        guard let key = try keychain.key(provider: ProviderKind.anthropic.rawValue) else {
            throw CleanupError(message: "Save an Anthropic API key in Settings → Provider.")
        }
        let url = try ProviderURL.endpoint(baseURL, "messages")
        let body = Request(
            model: model,
            maxTokens: 4096,
            system: instructions,
            messages: [ChatMessage(role: "user", content: message)]
        )
        let reply: Reply = try await client.post(
            body, to: url, headers: ["anthropic-version": Self.apiVersion], key: key, in: .xAPIKey, timeout: timeout
        )
        // A cut-off reply would silently lose the end of the dictation.
        guard reply.stopReason != "max_tokens" else {
            throw CleanupError(message: "The text is too long to clean.")
        }
        return CleanupPrompt.unwrap(reply.content.filter { $0.type == "text" }.compactMap(\.text).joined())
    }
}
