import Foundation

/// The scheme, host and port of a server. A key saved for one origin is never sent to another; on this Mac, different
/// ports are different programs.
struct ServerOrigin: Equatable, Sendable {
    let scheme: String
    let host: String
    let port: Int

    /// Nil unless this is an HTTP or HTTPS address with a host and no embedded user name or password.
    init?(_ url: URL) {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil
        else { return nil }
        self.scheme = scheme
        self.host = host
        port = url.port ?? (scheme == "https" ? 443 : 80)
    }

    var isThisMac: Bool {
        if host == "localhost" || host == "::1" { return true }
        // A strict parse, so `127.0.0.1.example.com` does not count.
        var address = in_addr()
        guard inet_pton(AF_INET, host, &address) == 1 else { return false }
        return UInt32(bigEndian: address.s_addr) >> 24 == 127
    }

    var mayReceiveKeys: Bool { scheme == "https" || isThisMac }

    var string: String { "\(scheme)://\(host.contains(":") ? "[\(host)]" : host):\(port)" }
}

/// A key and the one server it may be sent to. Printing, logging or dumping it does not show the key.
struct APIKey: Equatable, Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    let value: String
    let origin: ServerOrigin

    /// Throws a `CleanupError` that can be shown next to the key field.
    init(_ value: String, for baseURL: URL) throws {
        guard let origin = ServerOrigin(baseURL) else { throw CleanupError.badAddress }
        guard origin.mayReceiveKeys else { throw CleanupError.keyNeedsHTTPS }
        let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { throw CleanupError(message: "Enter an API key.") }
        // Visible ASCII only: a line break could add a header of its own.
        guard value.utf8.allSatisfy({ (0x21...0x7E).contains($0) }) else {
            throw CleanupError(message: "The API key contains a space or character that keys cannot have.")
        }
        self.value = value
        self.origin = origin
    }

    var description: String { "APIKey(hidden)" }
    var debugDescription: String { description }
    var customMirror: Mirror { Mirror(self, children: [:]) }
}

extension CleanupError {
    static let badAddress = CleanupError(
        message: "The base URL must start with https:// or http:// and must not contain a user name or password."
    )
    static let keyNeedsHTTPS = CleanupError(
        message: "API keys are only sent over HTTPS, except to this Mac. Use an https:// base URL."
    )
}
