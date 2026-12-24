import Foundation

/// A provider's own explanation for why it cannot run. Its message is shown to the user.
struct ProviderUnavailable: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Runs the chosen provider against a hard deadline and reports why the raw text was used.
struct CleanupRunner: TranscriptCleaning {
    struct Configuration: Sendable {
        var processor: any TranscriptPostProcessor
        var providerName: String
        var systemPrompt: String
        var timeout: TimeInterval
    }

    static let defaultTimeout: TimeInterval = 5
    static let timeoutRange: ClosedRange<TimeInterval> = 2...15

    /// Read at each dictation, so settings changes apply at once.
    let configuration: @Sendable () -> Configuration

    func clean(_ rawTranscript: String) async -> CleanupOutcome {
        let configuration = configuration()
        let name = configuration.providerName
        let (results, result) = AsyncStream<CleanupOutcome>.makeStream()

        // Unstructured on purpose: a task group would wait for a provider that ignores cancellation.
        let work = Task {
            do {
                let text = try await configuration.processor.clean(
                    rawTranscript: rawTranscript,
                    systemPrompt: configuration.systemPrompt,
                    timeout: configuration.timeout
                )
                let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                // Only for the built-in prompts: your own may ask for a rewrite or a translation.
                let answered = CleanupPrompt.builtIn.contains(configuration.systemPrompt)
                    && !CleanupPrompt.isEdit(text, of: rawTranscript)
                if isEmpty {
                    result.yield(.usedRaw(.emptyResponse, provider: name))
                } else if answered {
                    result.yield(.usedRaw(.failed("The model answered instead of editing."), provider: name))
                } else {
                    result.yield(.cleaned(text, provider: name))
                }
            } catch let error as ProviderUnavailable {
                result.yield(.usedRaw(.unavailable(error.message), provider: name))
            } catch {
                // Not `localizedDescription` of an unknown error: it could quote the request.
                let message = (error as? CleanupError)?.message ?? "Cleanup failed."
                result.yield(.usedRaw(.failed(message), provider: name))
            }
        }
        let deadline = Task {
            try? await Task.sleep(for: .seconds(configuration.timeout))
            if !Task.isCancelled { result.yield(.usedRaw(.timedOut, provider: name)) }
        }
        defer {
            work.cancel()
            deadline.cancel()
            result.finish()
        }

        for await outcome in results { return outcome }
        return .usedRaw(.failed("Cleanup failed."), provider: name)
    }
}

/// A failure whose message is safe to show and save: it never quotes the transcript, prompt or keys.
struct CleanupError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
