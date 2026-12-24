import Foundation

/// The models a server offers, from its `/v1/models` list.
struct ModelCatalog: Sendable {
    private struct Reply: Decodable {
        struct Model: Decodable { let id: String }
        let data: [Model]
    }

    let keychain: KeychainStore
    let client: ProviderHTTPClient

    func models(for kind: ProviderKind, baseURL: String) async throws -> [String] {
        var url = try ProviderURL.endpoint(baseURL, "models")
        let key = kind == .ollama ? nil : try keychain.key(provider: kind.rawValue)
        var headers: [String: String] = [:]
        if kind == .anthropic {
            guard key != nil else { throw CleanupError(message: "Save an Anthropic API key first.") }
            headers["anthropic-version"] = AnthropicProcessor.apiVersion
            // One page holds them all; the default page is 20.
            url.append(queryItems: [URLQueryItem(name: "limit", value: "1000")])
        }
        let reply: Reply = try await client.get(
            url, headers: headers, key: key, in: kind == .anthropic ? .xAPIKey : .bearer, timeout: 10
        )
        return reply.data.map(\.id).sorted()
    }
}
