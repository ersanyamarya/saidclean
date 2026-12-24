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

    var label: String {
        let symbols: [(Int, String)] = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.filter { modifiers & UInt32($0.0) != 0 }.map(\.1).joined() + keyName
    }
}

/// The system-wide shortcut registration.
@MainActor
protocol HotkeyRegistering: AnyObject {
    var onEvent: ((_ pressed: Bool) -> Void)? { get set }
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
    private(set) var hotkey: Hotkey
    private(set) var errorMessage: String?
    @ObservationIgnored private let registrar: any HotkeyRegistering
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var handle: Int?

    init(
        registrar: any HotkeyRegistering,
        defaults: UserDefaults = .standard,
        onPress: @escaping () -> Void,
        onRelease: @escaping () -> Void
    ) {
        self.registrar = registrar
        self.defaults = defaults
        hotkey = defaults.data(forKey: SettingsKeys.hotkey)
            .flatMap { try? JSONDecoder().decode(Hotkey.self, from: $0) } ?? .default
        registrar.onEvent = { pressed in pressed ? onPress() : onRelease() }
    }

    func start() {
        guard handle == nil else { return }
        do {
            handle = try registrar.register(hotkey)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Releases the shortcut while a new one is being recorded, so pressing it reaches the recorder.
    func stop() {
        if let handle { registrar.unregister(handle) }
        handle = nil
    }

    /// Keeps the old shortcut if the new one cannot be registered.
    func change(to new: Hotkey) {
        guard new.hasModifier else {
            errorMessage = "Include ⌘, ⌥ or ⌃ in the shortcut."
            start()
            return
        }
        do {
            let newHandle = try registrar.register(new)
            stop()
            handle = newHandle
            hotkey = new
            errorMessage = nil
            defaults.set(try? JSONEncoder().encode(new), forKey: SettingsKeys.hotkey)
        } catch {
            start()
            errorMessage = error.localizedDescription
        }
    }
}

final class CarbonHotkeyRegistrar: HotkeyRegistering {
    var onEvent: ((Bool) -> Void)?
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
                return MainActor.assumeIsolated {
                    let registrar = Unmanaged<CarbonHotkeyRegistrar>.fromOpaque(context).takeUnretainedValue()
                    guard signature == registrar.signature else { return OSStatus(eventNotHandledErr) }
                    registrar.onEvent?(pressed)
                    return noErr
                }
            },
            types.count, &types, Unmanaged.passUnretained(self).toOpaque(), &handler
        )
        guard status == noErr else { throw HotkeyRegistrationError(status: status) }
    }
}
