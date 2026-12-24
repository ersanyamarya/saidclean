import AppKit
import Testing
@testable import DictationCore

@MainActor
private final class FakePasteSystem: PasteSystem {
    var frontmostProcess: pid_t? = 10
    var running: Set<pid_t> = [10]
    var activationWorks = true
    var hasAccessibility = true
    var isSecureInputActive = false
    var areModifiersHeld = false
    var activated: [pid_t] = []
    var pastes = 0
    var onPaste: () -> Void = {}

    func isRunning(_ process: pid_t) -> Bool { running.contains(process) }
    func activate(_ process: pid_t) {
        activated.append(process)
        if activationWorks { frontmostProcess = process }
    }
    func postPaste() -> Bool {
        pastes += 1
        onPaste()
        return true
    }
}

@MainActor
struct PasteServiceTests {
    private let target = DeliveryTarget(processIdentifier: 10)
    private let system = FakePasteSystem()
    private let clipboard = ClipboardService(pasteboard: NSPasteboard(name: .init("saidclean.tests.\(UUID())")))
    private let image = NSPasteboard.PasteboardType.png

    private func service(keepsCopy: Bool) -> PasteService {
        PasteService(
            clipboard: clipboard, system: system, keepsCopy: { keepsCopy },
            restoreDelay: .milliseconds(50), waitLimit: .milliseconds(60)
        )
    }

    private func copyImage() {
        clipboard.pasteboard.clearContents()
        clipboard.pasteboard.setData(Data([1, 2, 3]), forType: image)
    }

    private var text: String? { clipboard.pasteboard.string(forType: .string) }

    @Test func pastesAndKeepsTheCopy() async throws {
        let result = try await service(keepsCopy: true).deliver("hello", to: target)
        #expect(result == .pasted)
        #expect(system.pastes == 1)
        #expect(system.activated.isEmpty)
        try await Task.sleep(for: .milliseconds(120))
        #expect(text == "hello")
    }

    @Test func restoresAnImageAfterPasting() async throws {
        copyImage()
        var seen: String?
        system.onPaste = { seen = text }
        let service = service(keepsCopy: false)
        _ = try await service.deliver("hello", to: target)
        await service.restoreTask?.value
        #expect(seen == "hello")
        #expect(clipboard.pasteboard.data(forType: image) == Data([1, 2, 3]))
    }

    @Test func twoQuickDictationsStillRestoreTheOriginal() async throws {
        copyImage()
        let service = service(keepsCopy: false)
        _ = try await service.deliver("one", to: target)
        _ = try await service.deliver("two", to: target)
        await service.restoreTask?.value
        #expect(clipboard.pasteboard.data(forType: image) == Data([1, 2, 3]))
    }

    @Test func leavesANewerCopyAlone() async throws {
        copyImage()
        let service = service(keepsCopy: false)
        _ = try await service.deliver("hello", to: target)
        _ = clipboard.write("copied by someone else")
        await service.restoreTask?.value
        #expect(text == "copied by someone else")
    }

    enum Blocker: CaseIterable {
        case noAccessibility, appClosed, secureInput, activationFailed, keysHeld
    }

    @Test(arguments: Blocker.allCases)
    func keepsTheTextWhenItCannotPaste(blocker: Blocker) async throws {
        let expected: ClipboardReason
        switch blocker {
        case .noAccessibility: system.hasAccessibility = false; expected = .noAccessibility
        case .appClosed: system.running = []; expected = .appClosed
        case .secureInput: system.isSecureInputActive = true; expected = .secureInput
        case .activationFailed:
            system.frontmostProcess = 99
            system.activationWorks = false
            expected = .activationFailed
        case .keysHeld: system.areModifiersHeld = true; expected = .keysHeld
        }
        copyImage()
        let result = try await service(keepsCopy: false).deliver("hello", to: target)
        #expect(result == .leftOnClipboard(expected))
        #expect(system.pastes == 0)
        try await Task.sleep(for: .milliseconds(120))
        #expect(text == "hello")
    }

    @Test func switchesBackToTheTargetApp() async throws {
        system.frontmostProcess = 99
        #expect(try await service(keepsCopy: true).deliver("hello", to: target) == .pasted)
        #expect(system.activated == [10])
    }
}
