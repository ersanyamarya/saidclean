/// Starts microphone capture and speech recognition.
@MainActor
protocol SpeechTranscribing {
    /// Starts capturing audio and returns at once; slow work such as starting the analyzer happens in the background
    /// while audio is buffered. Failures, including a missing permission, arrive through `events`.
    func startSession() -> any SpeechSession
}

/// One recording. A new one is made for every dictation, so an old recording cannot affect a new one.
@MainActor
protocol SpeechSession: AnyObject {
    /// Ends normally only after the last result has been sent. Ends with an error if speech fails; its
    /// `localizedDescription` is shown to the user. The microphone must be released before the stream ends.
    var events: AsyncThrowingStream<SpeechEvent, any Error> { get }

    /// Ends the audio input. Audio already captured is still transcribed, even if the analyzer is not ready yet.
    func finish()

    /// Releases the microphone and drops any remaining work.
    func cancel()
}

enum SpeechEvent: Equatable, Sendable {
    /// Everything heard so far, final and volatile text together. Replaces the previous transcript.
    case transcript(String)
    /// Voice intensity from 0 to 1.
    case level(Float)
}
