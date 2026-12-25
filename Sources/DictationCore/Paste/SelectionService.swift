import Foundation

/// The text selected in the app in front.
@MainActor
protocol SelectionReading {
    func selectedText() async -> String?
}

struct NoSelection: SelectionReading {
    func selectedText() async -> String? { nil }
}

/// The parts of macOS that reading a selection touches.
@MainActor
protocol SelectionSystem: PasteSystem {
    /// Read through Accessibility. Many apps do not offer it.
    var focusedSelection: String? { get }
    /// Sends Cmd+C.
    func postCopy() -> Bool
}

extension LivePasteSystem: SelectionSystem {}

/// Asks Accessibility first. Otherwise copies the selection, reads it and puts the clipboard back.
struct SelectionService: SelectionReading {
    var clipboard = ClipboardService()
    var system: any SelectionSystem = LivePasteSystem()
    /// Long, because in hold-to-talk the keys stay down for the whole dictation.
    var releaseLimit: Duration = .seconds(120)
    var copyLimit: Duration = .milliseconds(500)

    func selectedText() async -> String? {
        guard system.hasAccessibility, !system.isSecureInputActive, let process = system.frontmostProcess
        else { return nil }
        if let text = nonBlank(system.focusedSelection) { return text }

        // Held shortcut keys would turn Cmd+C into a different shortcut.
        guard await wait(upTo: releaseLimit, until: { !system.areModifiersHeld }),
              system.frontmostProcess == process, !system.isSecureInputActive else { return nil }
        let saved = clipboard.save()
        let before = clipboard.changeCount
        guard system.postCopy(), await wait(upTo: copyLimit, until: { clipboard.changeCount != before })
        else { return nil }
        let count = clipboard.changeCount
        let text = clipboard.pasteboard.string(forType: .string)
        clipboard.restore(saved, ifUnchangedSince: count)
        return nonBlank(text)
    }

    private func nonBlank(_ text: String?) -> String? {
        text?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? text : nil
    }

    private func wait(upTo limit: Duration, until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while !condition() {
            if Task.isCancelled || ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }
}
