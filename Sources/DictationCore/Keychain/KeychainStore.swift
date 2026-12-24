import Foundation
import Security

/// The four Keychain calls, so tests never touch the user's real items.
protocol KeychainItems: Sendable {
    func add(_ attributes: [String: Any]) -> OSStatus
    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: Any?)
    func update(_ query: [String: Any], to attributes: [String: Any]) -> OSStatus
    func delete(_ query: [String: Any]) -> OSStatus
}

struct SystemKeychainItems: KeychainItems {
    func add(_ attributes: [String: Any]) -> OSStatus { SecItemAdd(attributes as CFDictionary, nil) }

    func copyMatching(_ query: [String: Any]) -> (status: OSStatus, result: Any?) {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result)
    }

    func update(_ query: [String: Any], to attributes: [String: Any]) -> OSStatus {
        SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
    }

    func delete(_ query: [String: Any]) -> OSStatus { SecItemDelete(query as CFDictionary) }
}

/// API keys in the login keychain, one item per provider. Every error is a `CleanupError` that is safe to show.
///
/// Calls can block while macOS asks the user for access, so read keys off the main actor.
struct KeychainStore: Sendable {
    static let service = "com.sanyamarya.saidclean.api-key"

    /// The origin is stored inside the secret, not as an attribute: attributes are not protected, and changing one
    /// would redirect the key.
    private struct Secret: Codable {
        let key: String
        let origin: URL
    }

    private let items: any KeychainItems

    init(items: any KeychainItems = SystemKeychainItems()) {
        self.items = items
    }

    /// Adds the provider's key, or replaces the one it has.
    func save(_ key: APIKey, provider: String) throws {
        guard let origin = URL(string: key.origin.string),
              let data = try? JSONEncoder().encode(Secret(key: key.value, origin: origin))
        else { throw CleanupError(message: "The API key could not be saved.") }

        let query = query(provider)
        var status = items.add(query.merging([
            kSecAttrLabel as String: "Saidclean API key (\(provider))",
            kSecValueData as String: data,
        ]) { $1 })
        if status == errSecDuplicateItem {
            status = items.update(query, to: [kSecValueData as String: data])
        }
        try check(status, "saved")
    }

    /// Nil if the provider has no key.
    func key(provider: String) throws -> APIKey? {
        let (status, result) = items.copyMatching(query(provider).merging([
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]) { $1 })
        if status == errSecItemNotFound { return nil }
        try check(status, "read")
        guard let data = result as? Data,
              let secret = try? JSONDecoder().decode(Secret.self, from: data),
              let key = try? APIKey(secret.key, for: secret.origin)
        else { throw CleanupError(message: "The saved API key is damaged. Replace it in Settings → Provider.") }
        return key
    }

    /// For Settings. Does not read the key, so macOS has no reason to ask for access.
    func hasKey(provider: String) throws -> Bool {
        let (status, _) = items.copyMatching(query(provider).merging([
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]) { $1 })
        if status == errSecItemNotFound { return false }
        try check(status, "read")
        return true
    }

    /// Succeeds if there is nothing to delete.
    func delete(provider: String) throws {
        let status = items.delete(query(provider))
        if status != errSecItemNotFound { try check(status, "removed") }
    }

    private func query(_ provider: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: provider,
            // The data protection keychain needs an entitlement this build lacks.
            kSecUseDataProtectionKeychain as String: false,
        ]
    }

    private func check(_ status: OSStatus, _ action: String) throws {
        switch status {
        case errSecSuccess:
            return
        case errSecUserCanceled, errSecAuthFailed, errSecInteractionNotAllowed:
            throw CleanupError(message: "The API key could not be \(action): macOS did not allow Keychain access.")
        default:
            throw CleanupError(message: "The API key could not be \(action) (Keychain error \(status)).")
        }
    }
}
