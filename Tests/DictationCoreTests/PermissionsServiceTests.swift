import AVFoundation
import Foundation
import Speech
import Testing
@testable import DictationCore

@MainActor
private final class FakePermissionsSystem: PermissionsSystem {
    var granted: Set<PermissionKind> = []
    var requested: [PermissionKind] = []
    var opened: [URL] = []

    func status(of kind: PermissionKind) -> PermissionStatus { granted.contains(kind) ? .granted : .notDetermined }
    func request(_ kind: PermissionKind) async {
        requested.append(kind)
        granted.insert(kind)
    }
    func open(_ url: URL) { opened.append(url) }
}

@MainActor
struct PermissionsServiceTests {
    @Test func refreshPicksUpChangesMadeOutsideTheApp() {
        let system = FakePermissionsSystem()
        let service = PermissionsService(system: system)
        #expect(service.status(of: .accessibility) == .notDetermined)
        system.granted = [.accessibility]
        service.refresh()
        #expect(service.status(of: .accessibility) == .granted)
        #expect(service.status(of: .microphone) == .notDetermined)
    }

    @Test func requestRefreshesTheStatus() async {
        let system = FakePermissionsSystem()
        let service = PermissionsService(system: system)
        await service.request(.microphone)
        #expect(system.requested == [.microphone])
        #expect(service.status(of: .microphone) == .granted)
    }

    @Test(arguments: [
        (PermissionKind.microphone, "Privacy_Microphone"),
        (.speechRecognition, "Privacy_SpeechRecognition"),
        (.accessibility, "Privacy_Accessibility"),
    ])
    func opensTheMatchingPane(kind: PermissionKind, pane: String) {
        let system = FakePermissionsSystem()
        PermissionsService(system: system).openSettings(for: kind)
        #expect(system.opened.map(\.absoluteString) == ["x-apple.systempreferences:com.apple.preference.security?\(pane)"])
    }

    @Test func mapsSystemStatuses() {
        #expect(PermissionStatus(AVAuthorizationStatus.authorized) == .granted)
        #expect(PermissionStatus(AVAuthorizationStatus.denied) == .denied)
        #expect(PermissionStatus(AVAuthorizationStatus.restricted) == .restricted)
        #expect(PermissionStatus(SFSpeechRecognizerAuthorizationStatus.notDetermined) == .notDetermined)
        #expect(PermissionStatus(SFSpeechRecognizerAuthorizationStatus.authorized) == .granted)
        #expect(PermissionStatus(accessibilityTrusted: false) == .notDetermined)
        #expect(PermissionStatus(accessibilityTrusted: true) == .granted)
    }
}
