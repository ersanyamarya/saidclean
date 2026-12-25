import AppKit
import Testing
@testable import DictationCore

@MainActor
struct DictationControllerTests {
    private let log = Log()
    private let speech: FakeSpeech
    private let overlay: FakeOverlay
    private let delivery: FakeDelivery
    private let cleaner: FakeCleaner
    private let history: FakeHistory
    private let mode = Mode()

    init() {
        speech = FakeSpeech(log: log)
        overlay = FakeOverlay(log: log)
        delivery = FakeDelivery(log: log)
        cleaner = FakeCleaner(log: log)
        history = FakeHistory(log: log)
    }

    private let selection = FakeSelection()

    private func makeController(finishTimeout: Duration = .seconds(60)) -> DictationController {
        DictationController(
            speech: speech, overlay: overlay, delivery: delivery, cleaner: cleaner, history: history,
            finishTimeout: finishTimeout, workflow: { [mode] _ in mode.workflow }, selection: selection
        )
    }

    private let copied = DictationState.finished(.delivered(.leftOnClipboard(.copyOnly), cleanupFailure: nil))

    // MARK: Selection

    @Test func theSelectionIsAddedUnchangedAfterTheWorkflow() async throws {
        selection.text = "let x = 1"
        cleaner.outcome = .cleaned("Why?", provider: "c")
        mode.workflow = ActiveWorkflow(name: "Shout") { .cleaned($0.uppercased(), provider: "w") }
        let controller = makeController()
        controller.hotkeyPressed(Shortcut(addsSelection: true))
        let session = try #require(speech.sessions.last)
        session.send(.transcript("why"))
        controller.hotkeyPressed()
        session.end()
        try await until { !delivery.delivered.isEmpty }
        #expect(delivery.delivered == ["WHY?\n\n\"\"\"\nlet x = 1\n\"\"\""])
    }

    @Test func theSelectionIsNotReadWithoutThatOption() async throws {
        selection.text = "secret"
        let controller = makeController()
        try dictate(controller)
        try await until { !delivery.delivered.isEmpty }
        #expect(delivery.delivered == ["hello"])
    }

    // MARK: Workflows

    private func dictate(_ controller: DictationController) throws {
        controller.hotkeyPressed()
        let session = try #require(speech.sessions.last)
        session.send(.transcript("hello"))
        controller.hotkeyPressed()
        session.end()
    }

    @Test func aWorkflowRewritesTheCleanedTextBeforeItIsDelivered() async throws {
        cleaner.outcome = .cleaned("Hello.", provider: "c")
        mode.workflow = ActiveWorkflow(name: "Shout") { .cleaned($0.uppercased(), provider: "w") }
        let controller = makeController()
        try dictate(controller)
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["HELLO."])
        #expect(history.saved.last?.cleanedTranscript == "Hello.")
        #expect(history.saved.last?.workflowOutput == "HELLO.")
    }

    @Test func aFailedWorkflowDeliversTheCleanedText() async throws {
        cleaner.outcome = .cleaned("Hello.", provider: "c")
        mode.workflow = ActiveWorkflow(name: "Shout") { _ in .usedRaw(.timedOut, provider: "w") }
        let controller = makeController()
        try dictate(controller)
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["Hello."])
        #expect(overlay.states.last == .fallback("Shout failed. Copied. Press Cmd+V to paste."))
        #expect(history.saved.last?.errorMessage == "Shout failed: Cleanup took too long.")
        #expect(history.saved.last?.status == "Workflow failed")
    }

    @Test func escapeWhileCleaningNeverStartsTheWorkflow() async throws {
        let ran = Mode()
        mode.workflow = ActiveWorkflow(name: "Shout") { [ran] text in
            await MainActor.run { ran.count += 1 }
            return .cleaned(text, provider: "w")
        }
        cleaner.gate.close()
        let controller = makeController()
        try dictate(controller)
        try await until { log.entries.contains("clean") }
        controller.cancel()
        cleaner.gate.open()
        try await until { history.saved.last?.errorMessage == HistoryEntry.cancelledMessage }
        #expect(ran.count == 0)
        #expect(delivery.delivered.isEmpty)
    }

    // MARK: Transitions

    @Test func startsIdle() {
        #expect(makeController().state == .idle)
        #expect(log.entries.isEmpty)
    }

    @Test func recordsTheTargetAndShowsTheOverlayBeforeStartingAudio() {
        let controller = makeController()
        controller.hotkeyPressed()
        #expect(controller.state == .listening)
        #expect(log.entries == ["target", "overlay Listening", "speech start"])
    }

    @Test func deliversTheTranscriptIncludingWordsThatArriveAfterStopping() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        let session = try #require(speech.sessions.first)
        session.send(.transcript("hello"))
        try await until { overlay.transcript == "hello" }

        controller.hotkeyPressed()
        #expect(controller.state == .processing)
        #expect(overlay.states.last == .processing)
        #expect(session.finishCount == 1)

        session.send(.transcript(" hello world "))
        session.end()
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["hello world"])
        #expect(delivery.targets == [DeliveryTarget(processIdentifier: 42)])
        #expect(overlay.states.last == .success("Copied. Press Cmd+V to paste."))
    }

    @Test func showsLevelsAndKeepsTheTranscript() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        speech.sessions[0].send(.transcript("hi"))
        speech.sessions[0].send(.level(0.7))
        try await until { overlay.levels.last == 0.7 }
        #expect(overlay.transcript == "hi")
        #expect(overlay.levels.count == 40)
    }

    @Test func escapeWhileListeningDeliversNothingButKeepsTheWords() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        speech.sessions[0].send(.transcript("half a sentence"))
        try await until { overlay.transcript == "half a sentence" }
        controller.cancel()
        #expect(controller.state == .finished(.cancelled))
        #expect(overlay.states.last == .cancelled)
        #expect(speech.sessions[0].cancelCount == 1)
        try await until { history.saved.count == 1 }
        #expect(history.saved.last?.errorMessage == "Cancelled")
        #expect(delivery.delivered.isEmpty)
        controller.hotkeyPressed()
        #expect(controller.state == .listening)
    }

    @Test func escapeWhileCleaningStopsThePaste() async throws {
        let controller = makeController()
        cleaner.gate.close()
        controller.hotkeyPressed()
        speech.sessions[0].send(.transcript("do not paste"))
        controller.hotkeyPressed()
        speech.sessions[0].end()
        try await until { log.entries.contains("clean") }
        controller.cancel()
        cleaner.gate.open()
        try await until { history.saved.count == 2 }
        #expect(history.saved.last?.errorMessage == "Cancelled")
        #expect(delivery.delivered.isEmpty)
        #expect(controller.state == .finished(.cancelled))
    }

    @Test func escapeDoesNothingWhenIdle() {
        let controller = makeController()
        controller.cancel()
        #expect(controller.state == .idle)
        #expect(log.entries.isEmpty)
    }

    @Test func startsAgainAfterFinishing() async throws {
        let controller = makeController()
        try await dictate("one", with: controller)
        try await until { controller.state == copied }
        controller.hotkeyPressed()
        #expect(controller.state == .listening)
        #expect(overlay.transcript == "")
        #expect(speech.sessions.count == 2)
    }

    @Test func startsAgainAfterAnError() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        speech.sessions[0].end(throwing: FakeError())
        try await until { controller.state == .error(message: "Fake failure.", transcript: "") }
        #expect(overlay.states.last == .error("Fake failure."))
        #expect(delivery.delivered.isEmpty)
        controller.hotkeyPressed()
        #expect(controller.state == .listening)
    }

    // MARK: Hotkey

    @Test func doublePressStartsThenStopsOneSession() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        controller.hotkeyPressed()
        controller.hotkeyPressed()
        #expect(controller.state == .processing)
        #expect(speech.sessions.count == 1)
        #expect(speech.sessions[0].finishCount == 1)
    }

    @Test func pressesWhileCleaningAndDeliveringAreIgnored() async throws {
        cleaner.gate.close()
        delivery.gate.close()
        let controller = makeController()
        try await dictate("hello", with: controller)

        try await until { log.entries.last == "clean" }
        controller.hotkeyPressed()
        #expect(controller.state == .processing)
        cleaner.gate.open()

        try await until { log.entries.last == "deliver" }
        controller.hotkeyPressed()
        #expect(controller.state == .processing)
        delivery.gate.open()

        try await until { controller.state == copied }
        #expect(speech.sessions.count == 1)
        #expect(delivery.delivered == ["hello"])
    }

    @Test func toggleIgnoresTheRelease() {
        let controller = makeController()
        controller.hotkeyPressed()
        controller.hotkeyReleased()
        #expect(controller.state == .listening)
    }

    @Test func holdToTalkStopsOnReleaseOnly() {
        let controller = makeController()
        controller.hotkeyMode = .holdToTalk
        controller.hotkeyReleased()
        #expect(controller.state == .idle)
        controller.hotkeyPressed()
        controller.hotkeyPressed()
        #expect(controller.state == .listening)
        controller.hotkeyReleased()
        controller.hotkeyReleased()
        #expect(controller.state == .processing)
        #expect(speech.sessions[0].finishCount == 1)
    }

    // MARK: Speech endings

    @Test func stopBeforeSpeechIsReadyStillWaitsForTheWords() async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        controller.hotkeyPressed()
        // The analyzer becomes ready only now and works through the buffered audio.
        speech.sessions[0].send(.transcript("quick note"))
        speech.sessions[0].end()
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["quick note"])
    }

    @Test(arguments: [nil, "", " \n"])
    func emptySpeechDeliversNothing(transcript: String?) async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        if let transcript { speech.sessions[0].send(.transcript(transcript)) }
        controller.hotkeyPressed()
        speech.sessions[0].end()
        try await until { controller.state == .finished(.noSpeech) }
        #expect(overlay.states.last == .noSpeech)
        #expect(delivery.delivered.isEmpty)
        #expect(history.saved.isEmpty)
    }

    @Test(arguments: [false, true])
    func speechFailurePartwayDeliversTheTextSoFar(afterStopping: Bool) async throws {
        let controller = makeController()
        controller.hotkeyPressed()
        speech.sessions[0].send(.transcript("partial text"))
        try await until { overlay.transcript == "partial text" }
        if afterStopping { controller.hotkeyPressed() }
        speech.sessions[0].end(throwing: FakeError())

        let message = "Fake failure. Text so far: Copied. Press Cmd+V to paste."
        try await until { controller.state == .error(message: message, transcript: "partial text") }
        #expect(delivery.delivered == ["partial text"])
        #expect(history.saved.first?.rawTranscript == "partial text")
        #expect(overlay.states.last == .error(message))
    }

    @Test func speechThatNeverFinishesDeliversTheTextSoFar() async throws {
        let controller = makeController(finishTimeout: .milliseconds(50))
        controller.hotkeyPressed()
        speech.sessions[0].send(.transcript("stuck"))
        try await until { overlay.transcript == "stuck" }
        controller.hotkeyPressed()
        try await until { delivery.delivered == ["stuck"] }
        try await until { if case .error(_, "stuck") = controller.state { true } else { false } }
        #expect(speech.sessions[0].cancelCount == 1)
    }

    @Test func lateResultsFromAnOldSessionAreIgnored() async throws {
        let controller = makeController(finishTimeout: .milliseconds(50))
        controller.hotkeyPressed()
        controller.hotkeyPressed()
        try await until { if case .error = controller.state { true } else { false } }

        controller.hotkeyPressed()
        let old = speech.sessions[0], new = speech.sessions[1]
        old.send(.transcript("old words"))
        old.send(.level(1))
        old.end(throwing: FakeError())
        new.send(.transcript("new words"))
        try await until { overlay.transcript == "new words" }
        // Longer than the old session's deadline.
        try await Task.sleep(for: .milliseconds(100))

        #expect(controller.state == .listening)
        #expect(!overlay.levels.contains(1))
        #expect(!overlay.states.contains { if case .listening("old words", _) = $0 { true } else { false } })
        #expect(new.cancelCount == 0)
        controller.hotkeyPressed()
        new.end()
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["new words"])
    }

    // MARK: Cleanup, delivery and history

    @Test func savesTheRawTranscriptBeforeCleanupThenUpdatesTheEntry() async throws {
        cleaner.outcome = .cleaned("Hello.", provider: "Fake")
        let controller = makeController()
        try await dictate("um hello", with: controller)
        try await until { history.saved.count == 2 }

        #expect(log.entries.suffix(5) == ["save", "clean", "deliver", "overlay Done", "save"])
        #expect(delivery.delivered == ["Hello."])
        let first = history.saved[0], last = history.saved[1]
        #expect(first.rawTranscript == "um hello")
        #expect(first.cleanedTranscript == nil)
        #expect(last.id == first.id)
        #expect(last.rawTranscript == "um hello")
        #expect(last.cleanedTranscript == "Hello.")
        #expect(last.providerName == "Fake")
        #expect(!last.didFallbackToRaw)
    }

    @Test(arguments: [
        (CleanupOutcome.usedRaw(.timedOut, provider: "Fake"), CleanupFailure.timedOut),
        (.cleaned("  ", provider: "Fake"), .emptyResponse),
    ])
    func failedCleanupDeliversTheRawTranscript(outcome: CleanupOutcome, failure: CleanupFailure) async throws {
        cleaner.outcome = outcome
        let controller = makeController()
        try await dictate("hello", with: controller)
        try await until { history.saved.count == 2 }
        #expect(controller.state == .finished(.delivered(.leftOnClipboard(.copyOnly), cleanupFailure: failure)))
        #expect(delivery.delivered == ["hello"])
        #expect(overlay.states.last == .fallback("Used raw transcript. Copied. Press Cmd+V to paste."))
        #expect(history.saved[1].didFallbackToRaw)
        #expect(history.saved[1].errorMessage == failure.message)
    }

    @Test func failedDeliveryKeepsTheText() async throws {
        delivery.error = DeliveryError.clipboardWriteFailed
        let controller = makeController()
        try await dictate("hello", with: controller)
        try await until { history.saved.count == 2 }
        let message = "Could not copy the text to the clipboard."
        #expect(controller.state == .error(message: message, transcript: "hello"))
        #expect(history.saved[1].errorMessage == message)
    }

    @Test func historyFailureDoesNotStopDelivery() async throws {
        history.error = FakeError()
        let controller = makeController()
        try await dictate("hello", with: controller)
        try await until { controller.state == copied }
        #expect(delivery.delivered == ["hello"])
    }

    private func dictate(_ text: String, with controller: DictationController) async throws {
        controller.hotkeyPressed()
        let session = try #require(speech.sessions.last)
        session.send(.transcript(text))
        controller.hotkeyPressed()
        session.end()
    }
}

@MainActor
struct ClipboardDeliveryTests {
    @Test func writesTheTextToThePasteboard() async throws {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let delivery = ClipboardDelivery(pasteboard: SystemPasteboard(pasteboard: pasteboard))
        #expect(try await delivery.deliver("hello", to: nil) == .leftOnClipboard(.copyOnly))
        #expect(pasteboard.string(forType: .string) == "hello")
    }

    @Test func reportsAFailedWrite() async {
        struct BrokenPasteboard: PasteboardWriting {
            func write(_ text: String) -> Bool { false }
        }
        await #expect(throws: DeliveryError.clipboardWriteFailed) {
            try await ClipboardDelivery(pasteboard: BrokenPasteboard()).deliver("hello", to: nil)
        }
    }
}

// MARK: Fakes

@MainActor
private func until(
    sourceLocation: SourceLocation = #_sourceLocation, _ condition: () -> Bool
) async throws {
    let deadline = ContinuousClock.now + .seconds(5)
    while !condition() {
        try #require(ContinuousClock.now < deadline, "Timed out waiting", sourceLocation: sourceLocation)
        try await Task.sleep(for: .milliseconds(1))
    }
}

/// The order of calls across all fakes.
@MainActor
private final class Log {
    var entries: [String] = []
}

/// Holds a fake call open until the test lets it continue.
@MainActor
private final class Gate {
    private var isOpen = true
    private var waiting: CheckedContinuation<Void, Never>?

    func close() { isOpen = false }
    func open() {
        isOpen = true
        waiting?.resume()
        waiting = nil
    }
    func pass() async {
        if !isOpen { await withCheckedContinuation { waiting = $0 } }
    }
}

@MainActor
private final class Mode {
    var workflow: ActiveWorkflow?
    var count = 0
}

private struct FakeError: LocalizedError {
    var errorDescription: String? { "Fake failure." }
}

@MainActor
private final class FakeSpeech: SpeechTranscribing {
    let log: Log
    var sessions: [FakeSpeechSession] = []

    init(log: Log) { self.log = log }

    func startSession() -> any SpeechSession {
        log.entries.append("speech start")
        let session = FakeSpeechSession()
        sessions.append(session)
        return session
    }
}

@MainActor
private final class FakeSpeechSession: SpeechSession {
    let events: AsyncThrowingStream<SpeechEvent, any Error>
    private let continuation: AsyncThrowingStream<SpeechEvent, any Error>.Continuation
    var finishCount = 0
    var cancelCount = 0

    init() { (events, continuation) = AsyncThrowingStream.makeStream() }

    func send(_ event: SpeechEvent) { continuation.yield(event) }
    func end(throwing error: (any Error)? = nil) { continuation.finish(throwing: error) }
    func finish() { finishCount += 1 }
    func cancel() { cancelCount += 1 }
}

@MainActor
private final class FakeOverlay: DictationOverlay {
    let log: Log
    var states: [OverlayState] = []

    init(log: Log) { self.log = log }

    var transcript: String? {
        if case let .listening(transcript, _) = states.last { transcript } else { nil }
    }
    var levels: [Float] {
        if case let .listening(_, levels) = states.last { levels } else { [] }
    }

    func show(_ state: OverlayState) {
        log.entries.append("overlay \(state.title)")
        states.append(state)
    }
}

@MainActor
private final class FakeSelection: SelectionReading {
    var text: String?
    func selectedText() async -> String? { text }
}

@MainActor
private final class FakeDelivery: TranscriptDelivery {
    let log: Log
    let gate = Gate()
    var error: (any Error)?
    var delivered: [String] = []
    var targets: [DeliveryTarget?] = []

    init(log: Log) { self.log = log }

    func currentTarget() -> DeliveryTarget? {
        log.entries.append("target")
        return DeliveryTarget(processIdentifier: 42)
    }

    func deliver(_ text: String, to target: DeliveryTarget?) async throws -> DeliveryResult {
        log.entries.append("deliver")
        await gate.pass()
        if let error { throw error }
        delivered.append(text)
        targets.append(target)
        return .leftOnClipboard(.copyOnly)
    }
}

@MainActor
private final class FakeCleaner: TranscriptCleaning {
    let log: Log
    let gate = Gate()
    var outcome = CleanupOutcome.skipped

    init(log: Log) { self.log = log }

    func clean(_ rawTranscript: String) async -> CleanupOutcome {
        log.entries.append("clean")
        await gate.pass()
        return outcome
    }
}

@MainActor
private final class FakeHistory: TranscriptHistory {
    let log: Log
    var error: (any Error)?
    var saved: [HistoryEntry] = []

    init(log: Log) { self.log = log }

    func save(_ entry: HistoryEntry) async throws {
        log.entries.append("save")
        if let error { throw error }
        saved.append(entry)
    }
}
