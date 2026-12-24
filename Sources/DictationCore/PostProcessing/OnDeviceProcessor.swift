import Foundation
import FoundationModels

enum OnDeviceStatus: Equatable, Sendable {
    case available
    case deviceNotEligible
    case notEnabled
    case modelNotReady
    case unavailable

    var explanation: String {
        switch self {
        case .available: "Ready. Text is cleaned on this Mac."
        case .deviceNotEligible: "This Mac does not support Apple Intelligence, so text is pasted as spoken."
        case .notEnabled: "Apple Intelligence is off. Turn it on in System Settings → Apple Intelligence & Siri."
        case .modelNotReady: "Apple's model is still downloading. Keep the Mac online and try again later."
        case .unavailable: "Apple's on-device model is unavailable, so text is pasted as spoken."
        }
    }

    init(_ availability: SystemLanguageModel.Availability) {
        self = switch availability {
        case .available: .available
        case .unavailable(.deviceNotEligible): .deviceNotEligible
        case .unavailable(.appleIntelligenceNotEnabled): .notEnabled
        case .unavailable(.modelNotReady): .modelNotReady
        case .unavailable: .unavailable
        }
    }
}

/// Apple's on-device model. The default provider: no key and no setup.
final class OnDeviceProcessor: TranscriptPostProcessor, @unchecked Sendable {
    /// The default guardrails refuse ordinary dictation that mentions sensitive topics, although cleanup only
    /// rewrites what the speaker said.
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)

    private let lock = NSLock()
    private var warm: (prompt: String, session: LanguageModelSession)?

    static var status: OnDeviceStatus { OnDeviceStatus(model.availability) }

    /// Called when recording starts, so the model is loading while the user speaks.
    func prewarm(systemPrompt: String) {
        guard Self.status == .available else { return }
        let session = LanguageModelSession(model: Self.model, instructions: systemPrompt)
        session.prewarm()
        lock.withLock { warm = (systemPrompt, session) }
    }

    /// A session remembers what it was told, so each dictation gets its own.
    private func takeSession(systemPrompt: String) -> LanguageModelSession {
        let ready = lock.withLock {
            defer { warm = nil }
            return warm?.prompt == systemPrompt ? warm?.session : nil
        }
        return ready ?? LanguageModelSession(model: Self.model, instructions: systemPrompt)
    }

    func clean(rawTranscript: String, systemPrompt: String, timeout: TimeInterval) async throws -> String {
        let status = Self.status
        guard status == .available else { throw ProviderUnavailable(message: status.explanation) }
        let session = takeSession(systemPrompt: systemPrompt)
        let text: String
        do {
            let response = try await session.respond(
                to: CleanupPrompt.exampleRequest(for: rawTranscript),
                options: GenerationOptions(samplingMode: .greedy)
            )
            text = CleanupPrompt.unwrap(response.content)
        } catch {
            throw CleanupError(message: Self.message(for: error))
        }
        // Only for the default prompt: your own may ask for a rewrite or a translation.
        guard systemPrompt != CleanupPrompt.default || CleanupPrompt.isEdit(text, of: rawTranscript) else {
            throw CleanupError(message: "Apple's model answered instead of editing.")
        }
        return text
    }

    private static func message(for error: any Error) -> String {
        let tooLong = "The text is too long to clean on this Mac."
        if #available(macOS 27, *), let error = error as? LanguageModelError {
            if case .contextSizeExceeded = error { return tooLong }
        }
        // The macOS 26 error type.
        if let error = error as? LanguageModelSession.GenerationError, case .exceededContextWindowSize = error {
            return tooLong
        }
        return "Apple's model could not clean this text."
    }
}
