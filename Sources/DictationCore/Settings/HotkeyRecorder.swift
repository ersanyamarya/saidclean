import AppKit
import Carbon.HIToolbox
import SwiftUI

struct HotkeyRecorder: View {
    let hotkeys: HotkeyService

    var body: some View {
        LabeledContent("Dictation shortcut") {
            RecorderButton(hotkeys: hotkeys, title: hotkeys.hotkey.label) { hotkeys.change(to: $0) }
        }
    }
}

/// Shows a shortcut's keys and records new ones when clicked.
struct RecorderButton: View {
    let hotkeys: HotkeyService
    let title: String
    let record: (Hotkey) -> Void
    @State private var monitor: Any?

    var body: some View {
        Button(monitor == nil ? title : "Type a shortcut (Esc cancels)") {
            monitor == nil ? beginRecording() : endRecording()
        }
        .accessibilityHint("Records a new shortcut")
        .onDisappear { if monitor != nil { endRecording() } }
    }

    private func beginRecording() {
        hotkeys.stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                endRecording()
            } else {
                let new = Hotkey(event: event)
                endRecording()
                record(new)
            }
            return nil
        }
    }

    private func endRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        hotkeys.start()
    }
}

extension Hotkey {
    init(event: NSEvent) {
        let flags: [(NSEvent.ModifierFlags, Int)] = [
            (.control, controlKey), (.option, optionKey), (.shift, shiftKey), (.command, cmdKey),
        ]
        let modifiers = flags.filter { event.modifierFlags.contains($0.0) }.reduce(0) { $0 | UInt32($1.1) }
        let special = [
            kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        ]
        let characters = event.charactersIgnoringModifiers?.uppercased() ?? ""
        let name = special[Int(event.keyCode)]
            ?? (characters.unicodeScalars.allSatisfy { $0.value > 32 && $0.value < 0xF700 } && !characters.isEmpty
                ? characters : "Key \(event.keyCode)")
        self.init(keyCode: UInt32(event.keyCode), modifiers: modifiers, keyName: name)
    }
}
