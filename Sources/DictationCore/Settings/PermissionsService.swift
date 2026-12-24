import AppKit
import AVFoundation
import Observation
import Speech

enum PermissionKind: CaseIterable, Sendable {
    case microphone, speechRecognition, accessibility

    var title: String {
        switch self {
        case .microphone: "Microphone"
        case .speechRecognition: "Speech Recognition"
        case .accessibility: "Accessibility"
        }
    }

    var reason: String {
        switch self {
        case .microphone: "Hears what you dictate."
        case .speechRecognition: "Turns your speech into text."
        case .accessibility: "Pastes the text into the app you are typing in."
        }
    }

    var settingsURL: URL {
        let pane = switch self {
        case .microphone: "Privacy_Microphone"
        case .speechRecognition: "Privacy_SpeechRecognition"
        case .accessibility: "Privacy_Accessibility"
        }
        return URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!
    }
}

enum PermissionStatus: Equatable, Sendable {
    case granted, notDetermined, denied, restricted

    var label: String {
        switch self {
        case .granted: "Granted"
        case .notDetermined: "Not granted yet"
        case .denied: "Denied"
        case .restricted: "Restricted by this Mac"
        }
    }

    init(_ status: AVAuthorizationStatus) {
        self = switch status {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    init(_ status: SFSpeechRecognizerAuthorizationStatus) {
        self = switch status {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        case .restricted: .restricted
        case .denied: .denied
        @unknown default: .denied
        }
    }

    /// macOS only says whether this process is trusted, never that the user refused.
    init(accessibilityTrusted: Bool) {
        self = accessibilityTrusted ? .granted : .notDetermined
    }
}

@MainActor
protocol PermissionsSystem {
    func status(of kind: PermissionKind) -> PermissionStatus
    func request(_ kind: PermissionKind) async
    func open(_ url: URL)
}

@MainActor
@Observable
final class PermissionsService {
    private(set) var statuses: [PermissionKind: PermissionStatus] = [:]
    @ObservationIgnored private let system: any PermissionsSystem

    init(system: any PermissionsSystem) {
        self.system = system
        refresh()
    }

    func status(of kind: PermissionKind) -> PermissionStatus {
        statuses[kind] ?? .notDetermined
    }

    func refresh() {
        let latest = Dictionary(uniqueKeysWithValues: PermissionKind.allCases.map { ($0, system.status(of: $0)) })
        if latest != statuses { statuses = latest }
    }

    func request(_ kind: PermissionKind) async {
        await system.request(kind)
        refresh()
    }

    func openSettings(for kind: PermissionKind) {
        system.open(kind.settingsURL)
    }
}

struct LivePermissionsSystem: PermissionsSystem {
    func status(of kind: PermissionKind) -> PermissionStatus {
        switch kind {
        case .microphone: PermissionStatus(AVCaptureDevice.authorizationStatus(for: .audio))
        case .speechRecognition: PermissionStatus(SFSpeechRecognizer.authorizationStatus())
        case .accessibility: PermissionStatus(accessibilityTrusted: AXIsProcessTrusted())
        }
    }

    func request(_ kind: PermissionKind) async {
        switch kind {
        case .microphone:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        case .speechRecognition:
            await Self.requestSpeechRecognition()
        case .accessibility:
            // The literal avoids the SDK's global constant, which Swift 6 rejects as not concurrency-safe.
            _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        }
    }

    func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    /// `nonisolated` because the callback arrives on a background queue.
    private nonisolated static func requestSpeechRecognition() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
        }
    }
}
