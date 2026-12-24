import Foundation

/// Sends JSON to a cleanup provider. The only code that puts an API key in a request.
///
/// Every failure is a `CleanupError` built from fixed text, a status code or a host name. Underlying errors are dropped,
/// because they can quote the request or the reply.
final class ProviderHTTPClient: Sendable {
    enum KeyHeader: Sendable {
        /// `Authorization: Bearer <key>`
        case bearer
        /// `x-api-key: <key>`
        case xAPIKey
    }

    private let session: URLSession
    /// Ignores the system proxy, which would carry plain HTTP meant for this Mac over the network.
    private let localSession: URLSession

    /// `protocolClasses` lets tests answer requests without a network.
    init(protocolClasses: [AnyClass] = []) {
        session = URLSession(configuration: Self.configuration(usesProxy: true, protocolClasses))
        localSession = URLSession(configuration: Self.configuration(usesProxy: false, protocolClasses))
    }

    deinit {
        session.finishTasksAndInvalidate()
        localSession.finishTasksAndInvalidate()
    }

    static func configuration(usesProxy: Bool, _ protocolClasses: [AnyClass] = []) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        if !usesProxy { configuration.connectionProxyDictionary = [:] }
        configuration.protocolClasses = protocolClasses + (configuration.protocolClasses ?? [])
        return configuration
    }

    /// Posts `body` and decodes the reply. Throws `CancellationError` if the task is cancelled.
    ///
    /// Do not put a key in `headers`: only `key` is checked against the server it was saved for.
    func post<Reply: Decodable>(
        _ body: some Encodable,
        to url: URL,
        headers: [String: String] = [:],
        key: APIKey?,
        in keyHeader: KeyHeader,
        timeout: TimeInterval
    ) async throws -> Reply {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        guard let data = try? JSONEncoder().encode(body) else {
            throw CleanupError(message: "The request could not be created.")
        }
        request.httpBody = data
        return try await send(request, key: key, in: keyHeader)
    }

    /// The same rules as `post`, for requests without a body.
    func get<Reply: Decodable>(
        _ url: URL,
        headers: [String: String] = [:],
        key: APIKey?,
        in keyHeader: KeyHeader,
        timeout: TimeInterval
    ) async throws -> Reply {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return try await send(request, key: key, in: keyHeader)
    }

    /// The only place a key is attached to a request.
    private func send<Reply: Decodable>(
        _ request: URLRequest,
        key: APIKey?,
        in keyHeader: KeyHeader
    ) async throws -> Reply {
        var request = request
        guard let url = request.url, let origin = ServerOrigin(url) else { throw CleanupError.badAddress }
        if let key {
            guard origin.mayReceiveKeys else { throw CleanupError.keyNeedsHTTPS }
            guard key.origin == origin else {
                throw CleanupError(message: """
                    The saved API key is for \(key.origin.string), not \(origin.string). Replace the key to use this server.
                    """)
            }
            switch keyHeader {
            case .bearer: request.setValue("Bearer \(key.value)", forHTTPHeaderField: "Authorization")
            case .xAPIKey: request.setValue(key.value, forHTTPHeaderField: "x-api-key")
            }
        }

        let reply: Data
        let response: URLResponse
        do {
            (reply, response) = try await (origin.isThisMac ? localSession : session)
                .data(for: request, delegate: RedirectRefuser())
        } catch {
            throw Self.failure(for: error)
        }
        guard let status = (response as? HTTPURLResponse)?.statusCode else { throw Self.malformedReply }
        guard (200..<300).contains(status) else { throw Self.failure(status: status, sentKey: key != nil) }
        // The decoding error is dropped: it can quote the reply.
        guard let decoded = try? JSONDecoder().decode(Reply.self, from: reply) else { throw Self.malformedReply }
        return decoded
    }

    /// Also for adapters, when a reply decodes but lacks the part they need.
    static let malformedReply = CleanupError(
        message: "The provider sent a reply Saidclean could not read. Check the base URL."
    )

    private static func failure(status: Int, sentKey: Bool) -> CleanupError {
        let message = switch status {
        case 300..<400: "The server redirected the request, which Saidclean does not follow. Check the base URL."
        case 401, 403: sentKey ? "The provider refused the API key." : "This provider needs an API key."
        case 404: "The provider did not find this model or address. Check the model name and base URL."
        case 429: "The provider's rate limit or quota was reached. Try again later."
        case 500...: "The provider is having problems (HTTP \(status)). Try again later."
        default: "The provider rejected the request (HTTP \(status))."
        }
        return CleanupError(message: message)
    }

    private static func failure(for error: any Error) -> any Error {
        switch (error as? URLError)?.code {
        case .cancelled:
            return CancellationError()
        case .timedOut:
            // Same words as the runner's own deadline, because either can fire first.
            return CleanupError(message: CleanupFailure.timedOut.message)
        case .appTransportSecurityRequiresSecureConnection:
            return CleanupError(message: "macOS blocked plain HTTP to this server. Use an https:// base URL.")
        case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate,
             .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid:
            return CleanupError(message: "A secure connection to the provider could not be made.")
        case .notConnectedToInternet:
            return CleanupError(message: "The provider could not be reached. This Mac is offline.")
        default:
            if error is CancellationError { return error }
            return CleanupError(message: "The provider could not be reached. Check the base URL and that it is running.")
        }
    }
}

/// Refuses every redirect, not only those to another host: a provider's API does not redirect, and following one could
/// carry the key and transcript elsewhere. The caller then sees the 3xx status.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        nil
    }
}
