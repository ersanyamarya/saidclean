import AppKit

/// Hands finished text to the user.
@MainActor
protocol TranscriptDelivery {
    /// Called when recording starts, before the overlay appears. Must be quick.
    func currentTarget() -> DeliveryTarget?

    /// Must return within a bounded time. Throws only if the text reached neither the app nor the clipboard.
    func deliver(_ text: String, to target: DeliveryTarget?) async throws -> DeliveryResult
}

/// The app that was frontmost when recording started.
struct DeliveryTarget: Equatable, Sendable {
    let processIdentifier: pid_t
}

enum DeliveryResult: Equatable, Sendable {
    case pasted
    case leftOnClipboard(ClipboardReason)

    var message: String {
        switch self {
        case .pasted: "Pasted."
        case let .leftOnClipboard(reason): "\(reason.explanation) Press Cmd+V to paste."
        }
    }
}

/// Why the text was not pasted.
enum ClipboardReason: Equatable, Sendable {
    /// This delivery never pastes.
    case copyOnly
    case noAccessibility
    case appClosed
    case activationFailed
    case secureInput
    case keysHeld
    case pasteFailed

    var explanation: String {
        switch self {
        case .copyOnly: "Copied."
        case .noAccessibility: "Allow Accessibility in Settings."
        case .appClosed: "The app was closed."
        case .activationFailed: "Could not switch back to the app."
        case .secureInput: "A password field is active."
        case .keysHeld: "Keys were still held down."
        case .pasteFailed: "Could not paste."
        }
    }
}

enum DeliveryError: LocalizedError {
    case clipboardWriteFailed

    var errorDescription: String? { "Could not copy the text to the clipboard." }
}

/// Leaves the text on the clipboard for a manual Cmd+V.
struct ClipboardDelivery: TranscriptDelivery {
    var pasteboard: any PasteboardWriting = SystemPasteboard()

    func currentTarget() -> DeliveryTarget? { nil }

    func deliver(_ text: String, to target: DeliveryTarget?) async throws -> DeliveryResult {
        guard pasteboard.write(text) else { throw DeliveryError.clipboardWriteFailed }
        return .leftOnClipboard(.copyOnly)
    }
}

@MainActor
protocol PasteboardWriting {
    /// Replaces the contents with `text`. Returns whether it worked.
    func write(_ text: String) -> Bool
}

struct SystemPasteboard: PasteboardWriting {
    var pasteboard = NSPasteboard.general

    func write(_ text: String) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }
}
