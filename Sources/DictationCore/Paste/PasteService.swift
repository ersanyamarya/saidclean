import AppKit
import Carbon.HIToolbox

/// The parts of macOS that pasting touches.
@MainActor
protocol PasteSystem {
    var frontmostProcess: pid_t? { get }
    func isRunning(_ process: pid_t) -> Bool
    func activate(_ process: pid_t)
    var hasAccessibility: Bool { get }
    var isSecureInputActive: Bool { get }
    var areModifiersHeld: Bool { get }
    /// Sends Cmd+V. Returns whether the events could be made; macOS does not say whether the app accepted them.
    func postPaste() -> Bool
}

/// Pastes into the app that was frontmost when recording started, or leaves the text on the clipboard and says why.
@MainActor
final class PasteService: TranscriptDelivery {
    /// How long the target app gets to read the clipboard before the old contents come back.
    /// Raise this if Chrome or VS Code ever paste the previous contents.
    static let restoreDelay: Duration = .milliseconds(500)

    private struct PendingRestore {
        let snapshot: PasteboardSnapshot
        var changeCount: Int
        var task: Task<Void, Never>?
    }

    private let clipboard: ClipboardService
    private let system: any PasteSystem
    private let keepsCopy: () -> Bool
    private let restoreDelay: Duration
    private let waitLimit: Duration
    private var pending: PendingRestore?

    /// Lets tests wait for the restore instead of guessing how long it takes.
    var restoreTask: Task<Void, Never>? { pending?.task }

    init(
        clipboard: ClipboardService = ClipboardService(),
        system: any PasteSystem = LivePasteSystem(),
        keepsCopy: @escaping () -> Bool,
        restoreDelay: Duration = PasteService.restoreDelay,
        waitLimit: Duration = .seconds(1.5)
    ) {
        self.clipboard = clipboard
        self.system = system
        self.keepsCopy = keepsCopy
        self.restoreDelay = restoreDelay
        self.waitLimit = waitLimit
    }

    func currentTarget() -> DeliveryTarget? {
        system.frontmostProcess.map(DeliveryTarget.init)
    }

    func deliver(_ text: String, to target: DeliveryTarget?) async throws -> DeliveryResult {
        // If our last transcript is still waiting to be replaced, the contents to keep are the ones from before it.
        var original: PasteboardSnapshot?
        if let pending, pending.changeCount == clipboard.changeCount { original = pending.snapshot }
        pending?.task?.cancel()
        pending = nil
        if !keepsCopy() { original = original ?? clipboard.save() } else { original = nil }

        guard let written = clipboard.write(text) else { throw DeliveryError.clipboardWriteFailed }

        if let reason = await paste(into: target) { return .leftOnClipboard(reason) }
        if let original { scheduleRestore(original, changeCount: written) }
        return .pasted
    }

    /// `nil` means Cmd+V was sent.
    private func paste(into target: DeliveryTarget?) async -> ClipboardReason? {
        guard system.hasAccessibility else { return .noAccessibility }
        guard let process = target?.processIdentifier, system.isRunning(process) else { return .appClosed }
        if system.isSecureInputActive { return .secureInput }
        if system.frontmostProcess != process {
            system.activate(process)
            guard await wait(until: { system.frontmostProcess == process }) else { return .activationFailed }
        }
        // A held Option would turn Cmd+V into a different shortcut.
        guard await wait(until: { !system.areModifiersHeld }) else { return .keysHeld }
        guard system.frontmostProcess == process else { return .activationFailed }
        return system.postPaste() ? nil : .pasteFailed
    }

    private func wait(until condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + waitLimit
        while !condition() {
            if ContinuousClock.now >= deadline { return false }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return true
    }

    private func scheduleRestore(_ snapshot: PasteboardSnapshot, changeCount: Int) {
        var restore = PendingRestore(snapshot: snapshot, changeCount: changeCount)
        restore.task = Task { [clipboard, restoreDelay] in
            try? await Task.sleep(for: restoreDelay)
            guard !Task.isCancelled else { return }
            clipboard.restore(snapshot, ifUnchangedSince: changeCount)
        }
        pending = restore
    }
}

struct LivePasteSystem: PasteSystem {
    var frontmostProcess: pid_t? { NSWorkspace.shared.frontmostApplication?.processIdentifier }

    func isRunning(_ process: pid_t) -> Bool {
        NSRunningApplication(processIdentifier: process).map { !$0.isTerminated } ?? false
    }

    func activate(_ process: pid_t) {
        NSRunningApplication(processIdentifier: process)?.activate()
    }

    var hasAccessibility: Bool { AXIsProcessTrusted() }
    var isSecureInputActive: Bool { IsSecureEventInputEnabled() }

    var areModifiersHeld: Bool {
        !CGEventSource.flagsState(.combinedSessionState)
            .intersection([.maskCommand, .maskAlternate, .maskControl, .maskShift]).isEmpty
    }

    func postPaste() -> Bool { postCommand(Self.keyCode(for: "v", fallback: kVK_ANSI_V)) }

    func postCopy() -> Bool { postCommand(Self.keyCode(for: "c", fallback: kVK_ANSI_C)) }

    private func postCommand(_ key: CGKeyCode) -> Bool {
        let source = CGEventSource(stateID: .combinedSessionState)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
        else { return false }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    var focusedSelection: String? {
        let system = AXUIElementCreateSystemWide()
        // An app that has stopped responding must not hold up the dictation.
        AXUIElementSetMessagingTimeout(system, 0.25)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(system, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        var selected: CFTypeRef?
        let element = focused as! AXUIElement
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success
        else { return nil }
        return selected as? String
    }

    /// Key codes are positions, so "V" moves on layouts such as Dvorak. Looked up with Command held,
    /// because some layouts switch back to QWERTY for shortcuts.
    static func keyCode(for letter: Character, fallback ansi: Int) -> CGKeyCode {
        let fallback = CGKeyCode(ansi)
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return fallback }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue() as Data
        return data.withUnsafeBytes { bytes in
            guard let layout = bytes.bindMemory(to: UCKeyboardLayout.self).baseAddress else { return fallback }
            for code in [fallback] + (0..<CGKeyCode(128)) {
                var deadKeys: UInt32 = 0
                var length = 0
                var characters = [UniChar](repeating: 0, count: 4)
                let status = UCKeyTranslate(
                    layout, code, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
                    OptionBits(kUCKeyTranslateNoDeadKeysBit), &deadKeys, characters.count, &length, &characters
                )
                if status == noErr, length == 1, characters[0] == UniChar(letter.asciiValue ?? 0) { return code }
            }
            return fallback
        }
    }
}
