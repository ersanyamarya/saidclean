import AppKit

/// Handles the editing shortcuts itself. Relying on the main menu fails here: SwiftUI owns it and can
/// replace the one a background app installs.
final class EditingWindow: NSWindow {
    static func action(for key: String, modifiers: NSEvent.ModifierFlags) -> Selector? {
        let held = modifiers.intersection([.command, .shift, .option, .control])
        if held == [.command, .shift] { return key.lowercased() == "z" ? Selector(("redo:")) : nil }
        guard held == .command else { return nil }
        return switch key.lowercased() {
        case "x": #selector(NSText.cut(_:))
        case "c": #selector(NSText.copy(_:))
        case "v": #selector(NSText.paste(_:))
        case "a": #selector(NSText.selectAll(_:))
        case "z": Selector(("undo:"))
        case "w": #selector(NSWindow.performClose(_:))
        default: nil
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if super.performKeyEquivalent(with: event) { return true }
        guard let action = Self.action(for: event.charactersIgnoringModifiers ?? "", modifiers: event.modifierFlags)
        else { return false }
        // Up the responder chain from the focused field.
        return firstResponder?.tryToPerform(action, with: self) ?? false
    }
}
