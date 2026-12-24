enum OverlayState: Equatable, Sendable {
    /// `levels` are voice intensities from 0 to 1, oldest first.
    case listening(transcript: String, levels: [Float])
    case processing
    case noSpeech
    case success(String)
    case fallback(String)
    /// The text is on the clipboard but did not reach the app.
    case notPasted(String)
    case error(String)

    /// Every state has words, so color is never the only signal.
    var title: String {
        switch self {
        case .listening: "Listening"
        case .processing: "Processing…"
        case .noSpeech: "No speech was heard"
        case .success: "Done"
        case .fallback: "Not cleaned"
        case .notPasted: "Not pasted"
        case .error: "Error"
        }
    }

    /// How long the overlay stays up by itself. `nil` means until something changes it.
    var autoDismissAfter: Duration? {
        switch self {
        case .success, .noSpeech: .seconds(1.5)
        case .fallback: .seconds(3)
        case .notPasted: .seconds(5)
        case .listening, .processing, .error: nil
        }
    }
}
