import Foundation

/// A cleanup provider, as in spec section 3.4. May throw or be slow; the `TranscriptCleaning` around it copes.
protocol TranscriptPostProcessor: Sendable {
    func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String
}

/// A model that can be sent any instructions and message. Cleanup and workflows both use one.
protocol TextModel: Sendable {
    func reply(to message: String, instructions: String, timeout: TimeInterval) async throws -> String
}

/// What the dictation controller calls. Owns the provider choice, prompt and timeout.
protocol TranscriptCleaning: Sendable {
    /// Never throws, and must return by its deadline even if a provider hangs, because delivery waits for it.
    func clean(_ rawTranscript: String) async -> CleanupOutcome
}

enum CleanupOutcome: Equatable, Sendable {
    /// No cleanup is set up. The raw transcript is the intended result.
    case skipped
    case cleaned(String, provider: String)
    /// Cleanup was tried and failed, so the raw transcript is used.
    case usedRaw(CleanupFailure, provider: String)
}

/// Messages are shown to the user and saved in history. They must not contain transcripts, prompts or keys.
enum CleanupFailure: Equatable, Sendable {
    case timedOut
    case emptyResponse
    case unavailable(String)
    case failed(String)

    var message: String {
        switch self {
        case .timedOut: "Cleanup took too long."
        case .emptyResponse: "Cleanup returned no text."
        case let .unavailable(message), let .failed(message): message
        }
    }
}

struct NoCleanup: TranscriptCleaning {
    func clean(_ rawTranscript: String) async -> CleanupOutcome { .skipped }
}
