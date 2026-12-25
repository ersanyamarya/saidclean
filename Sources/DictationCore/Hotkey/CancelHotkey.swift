import Carbon.HIToolbox

/// Holds Esc only while a dictation is running, so other apps get it the rest of the time.
@MainActor
final class CancelHotkey {
    private let registrar: any HotkeyRegistering
    private var handles: [Int] = []

    init(registrar: any HotkeyRegistering, onCancel: @escaping () -> Void) {
        self.registrar = registrar
        registrar.onEvent = { _, pressed in
            if pressed { onCancel() }
        }
    }

    /// Also with the dictation shortcut's modifiers, which are still down in hold-to-talk.
    func setActive(_ active: Bool, heldModifiers: UInt32) {
        if active, handles.isEmpty {
            handles = Set([0, heldModifiers]).compactMap { modifiers in
                try? registrar.register(Hotkey(keyCode: UInt32(kVK_Escape), modifiers: modifiers, keyName: "Esc"))
            }
        } else if !active {
            handles.forEach(registrar.unregister)
            handles = []
        }
    }
}
