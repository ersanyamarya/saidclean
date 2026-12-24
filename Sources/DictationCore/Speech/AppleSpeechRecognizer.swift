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
    /// Read at each dictation.
    var words: @Sendable () -> [String] = { CustomWords.load() }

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
        // Only the dictation engine listens to custom words; `SpeechTranscriber` ignores them.
        let words = words()
        if !words.isEmpty, let dictation = await Self.dictationTranscriber(),
           await AssetInventory.status(forModules: [dictation]) == .installed {
            try await run(dictation, words: words, audio: audio) {
                for try await result in dictation.results {
                    output.yield(SpeechResult(text: String(result.text.characters), isFinal: result.isFinal))
                }
            }
        } else {
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            try await run(transcriber, words: [], audio: audio) {
                for try await result in transcriber.results {
                    output.yield(SpeechResult(text: String(result.text.characters), isFinal: result.isFinal))
                }
            }
        }
    }

    static func dictationTranscriber() async -> DictationTranscriber? {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: SpeechLocale.preferred) else { return nil }
        return DictationTranscriber(
            locale: locale, contentHints: [], transcriptionOptions: [.punctuation],
            reportingOptions: [.volatileResults], attributeOptions: []
        )
    }

    private func run(
        _ module: any SpeechModule,
        words: [String],
        audio: AsyncThrowingStream<AudioChunk, any Error>,
        results: @escaping @Sendable () async throws -> Void
    ) async throws {
        guard await AssetInventory.status(forModules: [module]) == .installed,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module])
        else { throw SpeechRecognitionError.assetsMissing }

        let analyzer = SpeechAnalyzer(modules: [module])
        if !words.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = words
            try await analyzer.setContext(context)
        }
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
                group.addTask { try await results() }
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
