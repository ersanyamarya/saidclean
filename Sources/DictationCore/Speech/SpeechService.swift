import AVFoundation

struct SpeechResult: Sendable {
    let text: String
    let isFinal: Bool
}

/// Apple's recognizer. The result stream ends after the audio stream has ended and every result is out.
protocol SpeechRecognizing: Sendable {
    func results(for audio: AsyncThrowingStream<AudioChunk, any Error>) -> AsyncThrowingStream<SpeechResult, any Error>
}

/// Volatile text is a guess about the newest audio. Each new result replaces it until a final one arrives.
struct TranscriptAssembler {
    private var finalized = ""
    private var volatile = ""

    mutating func apply(_ result: SpeechResult) -> String {
        if result.isFinal {
            finalized += result.text
            volatile = ""
        } else {
            volatile = result.text
        }
        return finalized + volatile
    }
}

enum MicrophoneAccess {
    case granted, notDetermined, denied
}

@MainActor
struct MicrophoneAuthorization {
    var status: () -> MicrophoneAccess
    var request: () async -> Bool

    static let live = MicrophoneAuthorization(
        status: {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized: .granted
            case .notDetermined: .notDetermined
            default: .denied
            }
        },
        request: { await AVCaptureDevice.requestAccess(for: .audio) }
    )
}

enum SpeechServiceError: LocalizedError {
    case microphoneDenied

    var errorDescription: String? { "Allow the microphone for Saidclean in Settings → Permissions." }
}

@MainActor
struct SpeechService: SpeechTranscribing {
    var makeAudio: () -> any AudioCapturing = { MicrophoneCapture() }
    var recognizer: any SpeechRecognizing = AppleSpeechRecognizer()
    var authorization = MicrophoneAuthorization.live
    /// Recording goes on this long after stop, so the last word is not cut off.
    var tail: Duration = .milliseconds(200)
    var words: () -> [String] = { CustomWords.load() }

    func startSession() -> any SpeechSession {
        LiveSpeechSession(
            audio: makeAudio(), recognizer: recognizer, authorization: authorization, tail: tail,
            corrector: WordCorrector(words: words(), isRealWord: WordCorrector.systemWordCheck)
        )
    }
}

@MainActor
final class LiveSpeechSession: SpeechSession {
    let events: AsyncThrowingStream<SpeechEvent, any Error>
    private let continuation: AsyncThrowingStream<SpeechEvent, any Error>.Continuation
    private let audio: any AudioCapturing
    private let tail: Duration
    private var task: Task<Void, Never>?
    private var chunks: AsyncThrowingStream<AudioChunk, any Error>?
    private var isFinishing = false

    init(
        audio: any AudioCapturing,
        recognizer: any SpeechRecognizing,
        authorization: MicrophoneAuthorization,
        tail: Duration,
        corrector: WordCorrector
    ) {
        (events, continuation) = AsyncThrowingStream<SpeechEvent, any Error>.makeStream()
        self.audio = audio
        self.tail = tail
        let access = authorization.status()
        // Capture starts now, not once the analyzer is ready.
        if access == .granted { startCapture() }

        task = Task {
            do {
                if access != .granted {
                    guard access == .notDetermined, await authorization.request() else {
                        throw SpeechServiceError.microphoneDenied
                    }
                    if !isFinishing { startCapture() }
                }
                if let chunks {
                    var assembler = TranscriptAssembler()
                    for try await result in recognizer.results(for: chunks) {
                        continuation.yield(.transcript(corrector.correct(assembler.apply(result))))
                    }
                }
                audio.stop()
                continuation.finish()
            } catch {
                audio.stop()
                continuation.finish(throwing: error)
            }
        }
    }

    private func startCapture() {
        let continuation = continuation
        chunks = audio.start { continuation.yield(.level($0)) }
    }

    func finish() {
        guard !isFinishing else { return }
        isFinishing = true
        Task { [audio, tail] in
            try? await Task.sleep(for: tail)
            audio.stop()
        }
    }

    func cancel() {
        isFinishing = true
        task?.cancel()
        audio.stop()
        continuation.finish()
    }
}
