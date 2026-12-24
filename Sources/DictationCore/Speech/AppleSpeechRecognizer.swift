import AVFoundation
import Speech

enum SpeechRecognitionError: LocalizedError {
    case unsupportedDevice
    case unsupportedLanguage
    case assetsMissing

    var errorDescription: String? {
        switch self {
        case .unsupportedDevice: "This Mac does not support on-device speech recognition."
        case .unsupportedLanguage: "Speech recognition does not support this Mac's language."
        case .assetsMissing: "Speech files are not ready. See Settings → Permissions."
        }
    }
}

enum SpeechLocale {
    /// The first language in the Mac's language list. `Locale.current` follows the app's localizations instead.
    static var preferred: Locale {
        Locale.preferredLanguages.first.map(Locale.init(identifier:)) ?? .current
    }
}

struct AppleSpeechRecognizer: SpeechRecognizing {
    func results(for audio: AsyncThrowingStream<AudioChunk, any Error>) -> AsyncThrowingStream<SpeechResult, any Error> {
        let (stream, continuation) = AsyncThrowingStream<SpeechResult, any Error>.makeStream()
        let task = Task {
            do {
                try await transcribe(audio, into: continuation)
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    private func transcribe(
        _ audio: AsyncThrowingStream<AudioChunk, any Error>,
        into output: AsyncThrowingStream<SpeechResult, any Error>.Continuation
    ) async throws {
        guard SpeechTranscriber.isAvailable else { throw SpeechRecognitionError.unsupportedDevice }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: SpeechLocale.preferred) else {
            throw SpeechRecognitionError.unsupportedLanguage
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        guard await AssetInventory.status(forModules: [transcriber]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        else { throw SpeechRecognitionError.assetsMissing }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let (inputs, input) = AsyncStream<AnalyzerInput>.makeStream()
        try await analyzer.start(inputSequence: inputs)

        try await withTaskCancellationHandler {
            try await withThrowingTaskGroup(of: Void.self) { group in
                group.addTask {
                    var converter = BufferConverter(target: format)
                    for try await chunk in audio {
                        input.yield(AnalyzerInput(buffer: try converter.convert(chunk.buffer)))
                    }
                    input.finish()
                    try await analyzer.finalizeAndFinishThroughEndOfInput()
                }
                group.addTask {
                    for try await result in transcriber.results {
                        output.yield(SpeechResult(text: String(result.text.characters), isFinal: result.isFinal))
                    }
                }
                do {
                    try await group.waitForAll()
                } catch {
                    // Ends the result stream, or the group would wait for it forever.
                    input.finish()
                    await analyzer.cancelAndFinishNow()
                    throw error
                }
            }
        } onCancel: {
            input.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }
}
