import Foundation
import Security
import Testing
@testable import DictationCore

/// Behaves like the Keychain for one-item queries, in memory.
private final class FakeKeychainItems: KeychainItems, @unchecked Sendable {
    var stored: [String: Data] = [:]
    var labels: [String] = []
    var queries: [[String: Any]] = []
    /// When set, every call fails with it.
    var failure: OSStatus?

    private func account(_ query: [String: Any]) -> String {
        queries.append(query)
        return query[kSecAttrAccount as String] as? String ?? ""
    }

    func add(_ attributes: [String: Any]) -> OSStatus {
        let account = account(attributes)
        if let failure { return failure }
        guard stored[account] == nil else { return errSecDuplicateItem }
        stored[account] = attributes[kSecValueData as String] as? Data
        labels.append(attributes[kSecAttrLabel as String] as? String ?? "")
        return errSecSuccess
    }

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: Any?) {
        let account = account(query)
        if let failure { return (failure, nil) }
        guard let data = stored[account] else { return (errSecItemNotFound, nil) }
        return (errSecSuccess, query[kSecReturnData as String] as? Bool == true ? data : [String: Any]())
    }

    func update(_ query: [String: Any], to attributes: [String: Any]) -> OSStatus {
        let account = account(query)
        if let failure { return failure }
        guard stored[account] != nil else { return errSecItemNotFound }
        stored[account] = attributes[kSecValueData as String] as? Data
        return errSecSuccess
    }

    func delete(_ query: [String: Any]) -> OSStatus {
        let account = account(query)
        if let failure { return failure }
        return stored.removeValue(forKey: account) == nil ? errSecItemNotFound : errSecSuccess
    }
}

private let openAI = URL(string: "https://api.openai.com/v1")!

struct KeychainStoreTests {
    private let items = FakeKeychainItems()
    private var store: KeychainStore { KeychainStore(items: items) }

    @Test func savesReadsReplacesAndDeletes() throws {
        #expect(try store.key(provider: "openai") == nil)
        #expect(try !store.hasKey(provider: "openai"))

        try store.save(APIKey("sk-one", for: openAI), provider: "openai")
        #expect(try store.key(provider: "openai") == APIKey("sk-one", for: openAI))
        #expect(try store.hasKey(provider: "openai"))

        let local = URL(string: "http://[::1]:1234/v1")!
        try store.save(APIKey("sk-two", for: local), provider: "openai")
        #expect(try store.key(provider: "openai") == APIKey("sk-two", for: local))
        #expect(items.stored.count == 1)

        try store.delete(provider: "openai")
        #expect(try store.key(provider: "openai") == nil)
        try store.delete(provider: "openai")
    }

    @Test func providersHaveSeparateItems() throws {
        try store.save(APIKey("sk-a", for: openAI), provider: "a")
        try store.save(APIKey("sk-b", for: openAI), provider: "b")
        try store.delete(provider: "a")
        #expect(try store.key(provider: "a") == nil)
        #expect(try store.key(provider: "b")?.value == "sk-b")
    }

    @Test func usesTheLoginKeychainAndKeepsTheKeyOutOfAttributes() throws {
        try store.save(APIKey("sk-secret", for: openAI), provider: "a")
        #expect(items.queries.allSatisfy { $0[kSecUseDataProtectionKeychain as String] as? Bool == false })
        #expect(items.queries.allSatisfy { $0[kSecAttrService as String] as? String == KeychainStore.service })
        #expect(items.labels == ["Saidclean API key (a)"])
    }

    @Test func checkingForAKeyDoesNotReadIt() throws {
        _ = try store.hasKey(provider: "a")
        #expect(items.queries.last?[kSecReturnData as String] == nil)
    }

    @Test func failuresAreShownWithoutTheKey() throws {
        let key = try APIKey("sk-secret", for: openAI)
        items.failure = errSecInteractionNotAllowed
        let denied = "macOS did not allow Keychain access."
        #expect(message { try store.save(key, provider: "a") } == "The API key could not be saved: \(denied)")
        #expect(message { _ = try store.key(provider: "a") } == "The API key could not be read: \(denied)")
        #expect(message { _ = try store.hasKey(provider: "a") } == "The API key could not be read: \(denied)")
        items.failure = errSecIO
        #expect(message { try store.delete(provider: "a") }
            == "The API key could not be removed (Keychain error \(errSecIO)).")
    }

    @Test(arguments: ["sk-secret", #"{"key":"sk-secret","origin":"http://example.com"}"#])
    func damagedItemIsReportedWithoutQuotingIt(contents: String) {
        items.stored["a"] = Data(contents.utf8)
        #expect(message { _ = try store.key(provider: "a") }
            == "The saved API key is damaged. Replace it in Settings → Provider.")
    }
}

struct APIKeyTests {
    @Test func neverPrintsItsValue() throws {
        let key = try APIKey("sk-secret", for: openAI)
        var dumped = ""
        dump(["key": key], to: &dumped)
        for text in ["\(key)", String(reflecting: key), "\([key])", "\(Optional(key) as Any)", dumped] {
            #expect(!text.contains("sk-secret"))
        }
    }

    @Test func trimsPastedWhitespace() throws {
        #expect(try APIKey(" sk-one\n", for: openAI).value == "sk-one")
    }

    @Test(arguments: ["", " \n", "sk\r\nX-Other: 1", "sk one", "sk-é"])
    func refusesUnusableKeys(value: String) {
        #expect(message { _ = try APIKey(value, for: openAI) } != nil)
    }

    @Test func cannotBeSavedForPlainHTTPElsewhere() {
        #expect(message { _ = try APIKey("sk", for: URL(string: "http://example.com")!) }
            == CleanupError.keyNeedsHTTPS.message)
    }

    @Test(arguments: [
        ("http://localhost:11434", true), ("http://LOCALHOST", true), ("http://127.0.0.1:1", true),
        ("http://127.8.9.1", true), ("http://[::1]:80", true),
        ("http://127.0.0.1.example.com", false), ("http://localhost.example.com", false),
        ("http://192.168.1.5", false), ("http://0.0.0.0", false), ("http://my-mac.local", false),
        ("http://[::2]", false),
    ])
    func recognisesThisMac(url: String, expected: Bool) throws {
        #expect(try #require(ServerOrigin(URL(string: url)!)).isThisMac == expected)
    }

    @Test(arguments: ["ftp://example.com", "example.com/v1", "https://", "https://user:pw@example.com",
                      "http://localhost@example.com", "file:///etc/hosts"])
    func refusesOtherAddresses(url: String) throws {
        #expect(ServerOrigin(try #require(URL(string: url))) == nil)
    }

    @Test func originIncludesSchemeAndPortButNotPath() {
        func origin(_ url: String) -> ServerOrigin? { ServerOrigin(URL(string: url)!) }
        #expect(origin("https://API.example.com/v1") == origin("https://api.example.com:443"))
        #expect(origin("https://example.com") != origin("https://example.com:8443"))
        #expect(origin("http://localhost:443") != origin("https://localhost"))
    }
}

private func message(_ body: () throws -> Void) -> String? {
    do { try body() } catch { return (error as? CleanupError)?.message }
    return nil
}
