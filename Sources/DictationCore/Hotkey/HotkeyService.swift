import Carbon.HIToolbox
import Foundation
import Observation

struct Hotkey: Equatable, Codable, Sendable {
    var keyCode: UInt32
    /// Carbon modifier flags.
    var modifiers: UInt32
    var keyName: String

    static let `default` = Hotkey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey), keyName: "Space")

    /// Shift alone does not count: the hotkey would swallow ordinary typing.
    var hasModifier: Bool { modifiers & UInt32(cmdKey | optionKey | controlKey) != 0 }

    func isSameKeys(as other: Hotkey) -> Bool { keyCode == other.keyCode && modifiers == other.modifiers }

    var label: String {
        let symbols: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + keyName
    }
}

/// What a shortcut runs after cleanup.
enum WorkflowChoice: Codable, Hashable, Sendable {
    /// Whatever Mode is picked in the menu bar.
    case followMode
    case off
    case workflow(UUID)
}

struct Shortcut: Codable, Identifiable, Equatable, Sendable {
    var id = UUID()
    /// `nil` until keys are recorded.
    var hotkey: Hotkey?
    var workflow = WorkflowChoice.followMode
    /// Adds the selected text, unchanged, under what you said.
    var addsSelection = false

    static let primaryID = UUID(uuidString: "00000000-0000-0000-0000-000000000000")!
    static let initialExtras = [Shortcut(
        hotkey: Hotkey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey | shiftKey), keyName: "Space"),
        addsSelection: true
    )]
}

/// The system-wide shortcut registration.
@MainActor
protocol HotkeyRegistering: AnyObject {
    var onEvent: ((_ handle: Int, _ pressed: Bool) -> Void)? { get set }
    /// Registers `hotkey` next to any existing ones and returns its handle.
    func register(_ hotkey: Hotkey) throws -> Int
    func unregister(_ handle: Int)
}

struct HotkeyRegistrationError: LocalizedError {
    let status: Int32
    var errorDescription: String? { "macOS would not register that shortcut (error \(status)). Try another one." }
}

@MainActor
@Observable
final class HotkeyService {
    /// The main dictation shortcut. It follows the menu Mode and adds no selection.
    private(set) var hotkey: Hotkey
    /// The other shortcuts, each with its own options.
    private(set) var extras: [Shortcut]
    private(set) var errorMessage: String?
    @ObservationIgnored private let registrar: any HotkeyRegistering
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var handles: [Shortcut.ID: Int] = [:]

    init(
        registrar: any HotkeyRegistering,
        defaults: UserDefaults = .standard,
        onPress: @escaping (Shortcut) -> Void,
        onRelease: @escaping () -> Void
    ) {
        self.registrar = registrar
        self.defaults = defaults
        hotkey = defaults.data(forKey: SettingsKeys.hotkey)
            .flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) } ?? .default
        extras = defaults.data(forKey: SettingsKeys.shortcuts)
            .flatMap { try? JSONDecoder().decode([Shortcut].self, from: $0) } ?? Shortcut.initialExtras
        registrar.onEvent = { [weak self] handle, pressed in
            guard let self, let id = handles.first(where: { $0.value == handle })?.key,
                  let shortcut = all.first(where: { $0.id == id }) else { return }
            pressed ? onPress(shortcut) : onRelease()
        }
    }

    private var all: [Shortcut] { [Shortcut(id: Shortcut.primaryID, hotkey: hotkey)] + extras }

    func start() {
        var failure: String?
        for shortcut in all where handles[shortcut.id] == nil {
            guard let keys = shortcut.hotkey else { continue }
            do {
                handles[shortcut.id] = try registrar.register(keys)
            } catch {
                failure = "\(keys.label): \(error.localizedDescription)"
            }
        }
        errorMessage = failure
    }

    /// Releases the shortcuts while a new one is being recorded, so pressing it reaches the recorder.
    func stop() {
        handles.values.forEach(registrar.unregister)
        handles = [:]
    }

    /// Changes the main shortcut. Keeps the old one if the new one cannot be registered.
    func change(to new: Hotkey) {
        guard register(new, for: Shortcut.primaryID) else { return }
        hotkey = new
        defaults.set(try? JSONEncoder().encode(new), forKey: SettingsKeys.hotkey)
    }

    func add() {
        extras.append(Shortcut())
        saveExtras()
    }

    func remove(_ id: Shortcut.ID) {
        if let handle = handles.removeValue(forKey: id) { registrar.unregister(handle) }
        extras.removeAll { $0.id == id }
        saveExtras()
    }

    func update(_ shortcut: Shortcut) {
        guard let index = extras.firstIndex(where: { $0.id == shortcut.id }) else { return }
        if let keys = shortcut.hotkey, keys != extras[index].hotkey, !register(keys, for: shortcut.id) { return }
        extras[index] = shortcut
        saveExtras()
    }

    private func register(_ new: Hotkey, for id: Shortcut.ID) -> Bool {
        var failure: String?
        if !new.hasModifier {
            failure = "Include ⌘, ⌥ or ⌃ in the shortcut."
        } else if all.contains(where: { $0.id != id && $0.hotkey?.isSameKeys(as: new) == true }) {
            failure = "\(new.label) is already used by another shortcut."
        } else {
            do {
                let handle = try registrar.register(new)
                if let old = handles.updateValue(handle, forKey: id) { registrar.unregister(old) }
            } catch {
                failure = error.localizedDescription
            }
        }
        start()
        if let failure { errorMessage = failure }
        return failure == nil
    }

    private func saveExtras() {
        defaults.set(try? JSONEncoder().encode(extras), forKey: SettingsKeys.shortcuts)
    }
}

final class CarbonHotkeyRegistrar: HotkeyRegistering {
    var onEvent: ((Int, Bool) -> Void)?
    /// Tells this registrar's shortcuts apart from another's.
    private let signature: OSType
    private var references: [Int: EventHotKeyRef] = [:]
    private var nextID = 1
    private var handler: EventHandlerRef?

    init(signature: OSType = 0x53444C4E) {  // "SDLN"
        self.signature = signature
    }

    func register(_ hotkey: Hotkey) throws -> Int {
        try installHandler()
        let id = nextID
        nextID += 1
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            hotkey.keyCode, hotkey.modifiers,
            EventHotKeyID(signature: signature, id: UInt32(id)),
            GetApplicationEventTarget(), 0, &reference
        )
        guard status == noErr, let reference else { throw HotkeyRegistrationError(status: status) }
        references[id] = reference
        return id
    }

    func unregister(_ handle: Int) {
        if let reference = references.removeValue(forKey: handle) { UnregisterEventHotKey(reference) }
    }

    private func installHandler() throws {
        guard handler == nil else { return }
        var types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, context in
                guard let context else { return OSStatus(eventNotHandledErr) }
                let pressed = GetEventKind(event) == UInt32(kEventHotKeyPressed)
                var pressedID = EventHotKeyID()
                GetEventParameter(
                    event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                    MemoryLayout<EventHotKeyID>.size, nil, &pressedID
                )
                let signature = pressedID.signature
                // Carbon delivers application events on the main thread.
                let handle = Int(pressedID.id)
                return MainActor.assumeIsolated {
                    let registrar = Unmanaged<CarbonHotkeyRegistrar>.fromOpaque(context).takeUnretainedValue()
                    guard signature == registrar.signature else { return OSStatus(eventNotHandledErr) }
                    registrar.onEvent?(handle, pressed)
                    return noErr
                }
            },
            types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard status == noErr else { throw HotkeyRegistrationError(status: status) }
    }
}
