import Foundation
import Testing
@testable import DictationCore

struct ProviderURLTests {
    @Test(arguments: [
        "https://api.example.com", "https://api.example.com/", "https://api.example.com/v1", "https://api.example.com/v1/",
    ])
    func acceptsEveryShape(base: String) throws {
        let url = try ProviderURL.endpoint(base, "chat/completions")
        #expect(url.absoluteString == "https://api.example.com/v1/chat/completions")
    }

    @Test func keepsAPathPrefix() throws {
        let url = try ProviderURL.endpoint("https://openrouter.ai/api/v1", "chat/completions")
        #expect(url.absoluteString == "https://openrouter.ai/api/v1/chat/completions")
    }

    @Test(arguments: ["", "api.openai.com", "ftp://host"])
    func rejectsAddressesWithoutAScheme(base: String) {
        #expect(throws: CleanupError.self) { try ProviderURL.endpoint(base, "messages") }
    }
}

struct DefaultPromptGuardTests {
    private struct Reply: TranscriptPostProcessor {
        func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String {
            "Bonjour tout le monde"
        }
    }

    @Test func onlyTheDefaultPromptRejectsNewWords() async {
        func outcome(_ prompt: String) async -> CleanupOutcome {
            await CleanupRunner { .init(processor: Reply(), providerName: "p", systemPrompt: prompt, timeout: 2) }
                .clean("hello everyone")
        }
        #expect(await outcome("Translate to French") == .cleaned("Bonjour tout le monde", provider: "p"))
        #expect(await outcome(CleanupPrompt.default)
            == .usedRaw(.failed("The model answered instead of editing."), provider: "p"))
    }
}

private final class OneKey: KeychainItems, @unchecked Sendable {
    var secret: Data?
    func add(_ attributes: [String: Any]) -> OSStatus {
        secret = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: Any?) {
        secret.map { (errSecSuccess, $0) } ?? (errSecItemNotFound, nil)
    }
    func update(_ query: [String: Any], to attributes: [String: Any]) -> OSStatus { errSecItemNotFound }
    func delete(_ query: [String: Any]) -> OSStatus { errSecSuccess }
}

struct AdapterHTTPTests {
    enum Adapter: CaseIterable { case openAI, anthropic }

    private func run(_ adapter: Adapter, _ answer: StubServer.Answer, timeout: TimeInterval = 2) async throws -> CleanupOutcome {
        let base = "https://\(UUID().uuidString.lowercased()).example.com"
        let url = try #require(URL(string: base))
        StubServer.answer(url, with: answer)
        let keychain = KeychainStore(items: OneKey())
        try keychain.save(try APIKey("sk-test", for: url), provider: "x")
        let client = ProviderHTTPClient(protocolClasses: [StubServer.self])
        let processor: any TranscriptPostProcessor = switch adapter {
        case .openAI: OpenAICompatibleProcessor(baseURL: base, model: "m", keychain: keychain, client: client)
        case .anthropic: AnthropicProcessor(baseURL: base, model: "m", keychain: keychain, client: client)
        }
        return await CleanupRunner {
            .init(processor: processor, providerName: "p", systemPrompt: "custom", timeout: timeout)
        }.clean("raw words")
    }

    private func body(_ adapter: Adapter, _ text: String) -> String {
        switch adapter {
        case .openAI: #"{"choices":[{"message":{"content":"\#(text)"}}]}"#
        case .anthropic: #"{"content":[{"type":"text","text":"\#(text)"}],"stop_reason":"end_turn"}"#
        }
    }

    @Test func ollamaPicksAnInstalledModelAndSendsNoKey() async throws {
        let base = "https://\(UUID().uuidString.lowercased()).example.com"
        let url = try #require(URL(string: base))
        // One stubbed body serves both the model list and the completion.
        StubServer.answer(url, with: .reply(200, #"{"data":[{"id":"nomic-embed"},{"id":"llama"}],"choices":[{"message":{"content":"Clean."}}]}"#))
        let items = OneKey()
        let keychain = KeychainStore(items: items)
        try keychain.save(try APIKey("sk-test", for: url), provider: ProviderKind.openAICompatible.rawValue)
        let client = ProviderHTTPClient(protocolClasses: [StubServer.self])
        let processor = OllamaProcessor(
            baseURL: base, model: "", catalog: ModelCatalog(keychain: keychain, client: client), client: client
        )
        #expect(try await processor.clean(rawTranscript: "raw", systemPrompt: "p", timeout: 2) == "Clean.")
        let requests = StubServer.requests(to: url)
        #expect(requests.count == 2)
        #expect(requests.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == nil })
    }

    @Test func listsModelsSorted() async throws {
        let base = "https://\(UUID().uuidString.lowercased()).example.com"
        let url = try #require(URL(string: base))
        StubServer.answer(url, with: .reply(200, #"{"data":[{"id":"b"},{"id":"a"}]}"#))
        let catalog = ModelCatalog(
            keychain: KeychainStore(items: OneKey()),
            client: ProviderHTTPClient(protocolClasses: [StubServer.self])
        )
        #expect(try await catalog.models(for: .openAICompatible, baseURL: base) == ["a", "b"])
        #expect(StubServer.requests(to: url).first?.httpMethod == "GET")
        await #expect(throws: CleanupError.self) { try await catalog.models(for: .anthropic, baseURL: base) }
    }

    @Test(arguments: Adapter.allCases)
    func success(adapter: Adapter) async throws {
        #expect(try await run(adapter, .reply(200, body(adapter, "Clean."))) == .cleaned("Clean.", provider: "p"))
    }

    @Test(arguments: Adapter.allCases)
    func emptyReply(adapter: Adapter) async throws {
        #expect(try await run(adapter, .reply(200, body(adapter, ""))) == .usedRaw(.emptyResponse, provider: "p"))
    }

    @Test(arguments: Adapter.allCases, [401, 429])
    func httpErrors(adapter: Adapter, status: Int) async throws {
        let outcome = try await run(adapter, .reply(status, #"{"error":"sk-test raw words"}"#))
        guard case let .usedRaw(failure, _) = outcome else {
            Issue.record("Expected a fallback, got \(outcome)")
            return
        }
        #expect(!failure.message.contains("sk-test"))
        #expect(!failure.message.contains("raw words"))
        #expect(failure.message != "Cleanup failed.")
    }

    @Test(arguments: Adapter.allCases)
    func malformedReply(adapter: Adapter) async throws {
        let outcome = try await run(adapter, .reply(200, "<html>"))
        #expect(outcome == .usedRaw(.failed(ProviderHTTPClient.malformedReply.message), provider: "p"))
    }

    @Test(arguments: Adapter.allCases)
    func timeout(adapter: Adapter) async throws {
        let outcome = try await run(adapter, .never, timeout: 0.2)
        guard case .usedRaw = outcome else {
            Issue.record("Expected a fallback, got \(outcome)")
            return
        }
    }
}
