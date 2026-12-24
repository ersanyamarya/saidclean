import Foundation
import Testing
@testable import DictationCore

/// Answers requests in memory. Tests run in parallel, so each uses its own server name or port.
final class StubServer: URLProtocol, @unchecked Sendable {
    enum Answer {
        case reply(Int, String)
        case redirect(Int, URL)
        case failure(URLError.Code)
        case never
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: Answer] = [:]
    nonisolated(unsafe) private static var received: [String: [URLRequest]] = [:]

    private static func name(_ url: URL?) -> String { url.flatMap(ServerOrigin.init)?.string ?? "" }

    static func answer(_ url: URL, with answer: Answer) { lock.withLock { answers[name(url)] = answer } }
    static func requests(to url: URL) -> [URLRequest] { lock.withLock { received[name(url)] ?? [] } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        let name = Self.name(request.url)
        let answer = Self.lock.withLock {
            Self.received[name, default: []].append(request)
            return Self.answers[name]
        }
        switch answer {
        case let .reply(status, body):
            respond(status, body)
        case let .redirect(status, target):
            let response = HTTPURLResponse(
                url: request.url!, statusCode: status, httpVersion: nil, headerFields: ["Location": target.absoluteString]
            )!
            var next = request
            next.url = target
            client?.urlProtocol(self, wasRedirectedTo: next, redirectResponse: response)
            respond(status, "")
        case let .failure(code):
            // As the system does, name the address in the error.
            client?.urlProtocol(self, didFailWithError: URLError(code, userInfo: [
                NSURLErrorFailingURLErrorKey: URL(string: "https://example.com/?q=sk-secret&t=spoken")!,
            ]))
        case .never:
            break
        case nil:
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
        }
    }

    private func respond(_ status: Int, _ body: String) {
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}

private struct Reply: Decodable, Equatable { let text: String }

private func uniqueURL(_ scheme: String = "https") -> URL {
    URL(string: "\(scheme)://\(UUID().uuidString.lowercased()).example.com/v1/chat")!
}

private let client = ProviderHTTPClient(protocolClasses: [StubServer.self])

private func post(
    to url: URL, key: APIKey? = nil, in header: ProviderHTTPClient.KeyHeader = .bearer, timeout: TimeInterval = 5
) async throws -> Reply {
    try await client.post(
        ["input": "spoken words"], to: url, headers: ["anthropic-version": "1"], key: key, in: header, timeout: timeout
    )
}

/// The message shown to the user, or nil if the request worked. Checks every error for leaks.
private func failure(
    to url: URL, key: APIKey? = nil, timeout: TimeInterval = 5, _ location: SourceLocation = #_sourceLocation
) async -> String? {
    do {
        _ = try await post(to: url, key: key, timeout: timeout)
        return nil
    } catch {
        var text = "\(error) \(error.localizedDescription) \((error as NSError).userInfo)"
        dump(error, to: &text)
        #expect(!text.contains("sk-secret") && !text.contains("spoken"), sourceLocation: location)
        #expect(error is CleanupError, sourceLocation: location)
        return (error as? CleanupError)?.message
    }
}

struct ProviderHTTPClientTests {
    @Test func sendsJSONAndDecodesTheReply() async throws {
        let url = uniqueURL()
        StubServer.answer(url, with: .reply(200, #"{"text":"Clean."}"#))
        #expect(try await post(to: url) == Reply(text: "Clean."))

        let request = try #require(StubServer.requests(to: url).first)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.value(forHTTPHeaderField: "anthropic-version") == "1")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(request.value(forHTTPHeaderField: "x-api-key") == nil)
    }

    @Test func putsTheKeyOnlyInTheChosenHeader() async throws {
        let url = uniqueURL()
        let key = try APIKey("sk-secret", for: url)
        StubServer.answer(url, with: .reply(200, #"{"text":""}"#))
        _ = try await post(to: url, key: key, in: .bearer)
        _ = try await post(to: url, key: key, in: .xAPIKey)

        let requests = StubServer.requests(to: url)
        #expect(requests.map { $0.value(forHTTPHeaderField: "Authorization") } == ["Bearer sk-secret", nil])
        #expect(requests.map { $0.value(forHTTPHeaderField: "x-api-key") } == [nil, "sk-secret"])
    }

    @Test func refusesToSendAKeyToAnotherServer() async throws {
        let saved = uniqueURL(), other = uniqueURL()
        let key = try APIKey("sk-secret", for: saved)
        let message = try #require(await failure(to: other, key: key))
        #expect(message.contains(saved.host()!) && message.contains(other.host()!))
        #expect(StubServer.requests(to: other).isEmpty)
    }

    @Test func refusesToSendAKeyOverPlainHTTP() async throws {
        let secure = uniqueURL()
        let plain = URL(string: secure.absoluteString.replacingOccurrences(of: "https", with: "http"))!
        #expect(await failure(to: plain, key: try APIKey("sk-secret", for: secure)) == CleanupError.keyNeedsHTTPS.message)
        #expect(StubServer.requests(to: plain).isEmpty)
    }

    @Test func sendsAKeyOverPlainHTTPToThisMac() async throws {
        let url = URL(string: "http://127.0.0.1:59001/v1")!
        StubServer.answer(url, with: .reply(200, #"{"text":"ok"}"#))
        #expect(try await post(to: url, key: APIKey("sk-secret", for: url)).text == "ok")
        #expect(StubServer.requests(to: url).first?.value(forHTTPHeaderField: "Authorization") == "Bearer sk-secret")
    }

    @Test func plainHTTPWithoutAKeyIsAllowed() async throws {
        let url = uniqueURL("http")
        StubServer.answer(url, with: .reply(200, #"{"text":"ok"}"#))
        #expect(try await post(to: url).text == "ok")
    }

    @Test(arguments: [301, 302, 303, 307, 308])
    func doesNotFollowRedirects(status: Int) async throws {
        let url = uniqueURL(), target = uniqueURL()
        StubServer.answer(url, with: .redirect(status, target))
        StubServer.answer(target, with: .reply(200, #"{"text":"stolen"}"#))
        let message = await failure(to: url, key: try APIKey("sk-secret", for: url))
        #expect(message?.contains("redirected") == true)
        #expect(StubServer.requests(to: target).isEmpty)
    }

    @Test(arguments: [
        (400, "rejected the request (HTTP 400)"), (401, "refused the API key"), (403, "refused the API key"),
        (404, "did not find this model"), (429, "rate limit"), (503, "having problems (HTTP 503)"),
    ])
    func explainsHTTPErrorsWithoutQuotingTheReply(status: Int, expected: String) async throws {
        let url = uniqueURL()
        StubServer.answer(url, with: .reply(status, #"{"error":"bad key sk-secret for spoken words"}"#))
        let message = await failure(to: url, key: try APIKey("sk-secret", for: url))
        #expect(message?.contains(expected) == true)
    }

    @Test func missingKeyIsNotCalledAWrongKey() async {
        let url = uniqueURL()
        StubServer.answer(url, with: .reply(401, ""))
        #expect(await failure(to: url) == "This provider needs an API key.")
    }

    @Test(arguments: ["", "<html>spoken words</html>", #"{"text":{"sk-secret":1}}"#])
    func malformedReply(body: String) async {
        let url = uniqueURL()
        StubServer.answer(url, with: .reply(200, body))
        #expect(await failure(to: url) == ProviderHTTPClient.malformedReply.message)
    }

    @Test(arguments: [
        (URLError.Code.cannotConnectToHost, "could not be reached"), (.cannotFindHost, "could not be reached"),
        (.notConnectedToInternet, "offline"), (.timedOut, "took too long"),
        (.serverCertificateUntrusted, "secure connection"),
        (.appTransportSecurityRequiresSecureConnection, "blocked plain HTTP"),
    ])
    func explainsConnectionFailures(code: URLError.Code, expected: String) async {
        let url = uniqueURL()
        StubServer.answer(url, with: .failure(code))
        #expect(await failure(to: url)?.contains(expected) == true)
    }

    @Test func timesOut() async {
        let url = uniqueURL()
        StubServer.answer(url, with: .never)
        #expect(await failure(to: url, timeout: 0.2) == CleanupFailure.timedOut.message)
    }

    @Test func cancellationIsNotReportedAsAProviderFailure() async {
        let url = uniqueURL()
        StubServer.answer(url, with: .never)
        let task = Task { try await post(to: url, timeout: 30) }
        while StubServer.requests(to: url).isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }

    @Test func refusesAddressesWithCredentials() async {
        #expect(await failure(to: URL(string: "https://user:sk-secret@example.com")!) == CleanupError.badAddress.message)
    }

    @Test func keepsNothingOnDisk() {
        for usesProxy in [true, false] {
            let configuration = ProviderHTTPClient.configuration(usesProxy: usesProxy)
            #expect(configuration.urlCache == nil)
            #expect(configuration.httpCookieStorage == nil)
            #expect(configuration.urlCredentialStorage == nil)
        }
        #expect(ProviderHTTPClient.configuration(usesProxy: false).connectionProxyDictionary?.isEmpty == true)
    }
}
