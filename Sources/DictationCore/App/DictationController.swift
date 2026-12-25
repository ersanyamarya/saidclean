import Foundation
import Observation
import OSLog

enum DictationState: Equatable, Sendable {
    case idle
    case listening
    /// Waiting for the last words, then cleaning and delivering.
    case processing
    case finished(DictationOutcome)
    /// `transcript` is whatever text was received, whether or not it could be delivered.
    case error(message: String, transcript: String)
}

enum DictationOutcome: Equatable, Sendable {
    case noSpeech
    case cancelled
    /// `cleanupFailure` is set when the raw transcript replaced a failed cleanup.
    case delivered(DeliveryResult, cleanupFailure: CleanupFailure?)
}

enum HotkeyMode: Sendable {
    case toggle, holdToTalk
}

enum DictationError: LocalizedError {
    case speechDidNotFinish

    var errorDescription: String? { "Speech recognition did not finish, so the last words may be missing." }
}

@MainActor
protocol DictationOverlay {
    func show(_ state: OverlayState)
    /// The workflow mode to name while listening and processing.
    func setMode(_ name: String?)
}

extension DictationOverlay {
    func setMode(_ name: String?) {}
}

extension OverlayController: DictationOverlay {}

/// The single owner of a dictation, from hotkey to delivered text.
///
/// Speech can end by finishing, failing or missing its deadline. All three go through `speechEnded`, which acts once
/// per session, so the text is delivered exactly once. Presses are ignored while processing, so sessions never overlap.
@MainActor
@Observable
final class DictationController {
    private(set) var state: DictationState = .idle {
        didSet { onStateChange?(state) }
    }
    @ObservationIgnored var onStateChange: ((DictationState) -> Void)?
    /// The session being cleaned. Cleared by Esc, and once delivery starts, when it is too late to cancel.
    @ObservationIgnored private var cleaning: Session?
    var hotkeyMode: HotkeyMode = .toggle

    /// Set while speech is running, including the wait for the last words. Events from any other session are ignored.
    @ObservationIgnored private var session: Session?

    private let speech: any SpeechTranscribing
    private let overlay: any DictationOverlay
    private let delivery: any TranscriptDelivery
    private let cleaner: any TranscriptCleaning
    private let history: any TranscriptHistory
    private let finishTimeout: Duration
    private let workflow: @MainActor (WorkflowChoice) -> ActiveWorkflow?
    private let selection: any SelectionReading
    private let logger = Logger(subsystem: "com.sanyamarya.saidclean", category: "Dictation")

    /// `finishTimeout` is how long to wait for the last words after stopping. Each new result restarts it.
    init(
        speech: any SpeechTranscribing,
        overlay: any DictationOverlay,
        delivery: any TranscriptDelivery = ClipboardDelivery(),
        cleaner: any TranscriptCleaning = NoCleanup(),
        history: any TranscriptHistory = NoHistory(),
        finishTimeout: Duration = .seconds(10),
        workflow: @escaping @MainActor (WorkflowChoice) -> ActiveWorkflow? = { _ in nil },
        selection: any SelectionReading = NoSelection()
    ) {
        self.speech = speech
        self.overlay = overlay
        self.delivery = delivery
        self.cleaner = cleaner
        self.history = history
        self.finishTimeout = finishTimeout
        self.workflow = workflow
        self.selection = selection
    }

    /// `shortcut` matters only when the press starts a dictation.
    func hotkeyPressed(_ shortcut: Shortcut = Shortcut()) {
        switch state {
        case .idle, .finished, .error: start(shortcut)
        // When holding, the release stops it. Ignoring the press also recovers from a release that never arrived.
        case .listening: if hotkeyMode == .toggle { stop() }
        case .processing: break
        }
    }

    func hotkeyReleased() {
        if hotkeyMode == .holdToTalk, state == .listening { stop() }
    }

    /// Esc. Nothing is pasted or copied, but any words already heard are kept in History.
    func cancel() {
        guard state == .listening || state == .processing else { return }
        if let session {
            self.session = nil
            session.deadline?.cancel()
            session.listening?.cancel()
            session.speech.cancel()
            session.selection?.cancel()
            let raw = session.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            if !raw.isEmpty {
                let entry = HistoryEntry(
                    id: UUID(), timestamp: session.startedAt, rawTranscript: raw,
                    errorMessage: HistoryEntry.cancelledMessage
                )
                Task { await save(entry) }
            }
        } else if let cleaning {
            cleaning.selection?.cancel()
            self.cleaning = nil
        } else {
            return
        }
        state = .finished(.cancelled)
        overlay.show(.cancelled)
    }

    private func start(_ shortcut: Shortcut) {
        let target = delivery.currentTarget()
        let levels = [Float](repeating: 0, count: 40)
        state = .listening
        let workflow = workflow(shortcut.workflow)
        let labels = [workflow?.name, shortcut.addsSelection ? "+ selection" : nil].compactMap { $0 }
        overlay.setMode(labels.isEmpty ? nil : labels.joined(separator: " "))
        // Before audio, so the overlay never waits for the microphone.
        overlay.show(.listening(transcript: "", levels: levels))

        let session = Session(speech: speech.startSession(), target: target, levels: levels)
        session.workflow = workflow
        if shortcut.addsSelection { session.selection = Task { [selection] in await selection.selectedText() } }
        self.session = session
        session.listening = Task {
            do {
                for try await event in session.speech.events { receive(event, from: session) }
                speechEnded(session, error: nil)
            } catch {
                speechEnded(session, error: error)
            }
        }
    }

    private func stop() {
        guard let session else { return }
        // With a selection, the text goes where you are now: you may have left the app you selected it in.
        if session.selection != nil { session.stopTarget = delivery.currentTarget() }
        showProcessing()
        startDeadline(for: session)
        session.speech.finish()
    }

    private func receive(_ event: SpeechEvent, from session: Session) {
        guard session === self.session else { return }
        switch event {
        case let .transcript(text):
            session.transcript = text
            if state == .processing { startDeadline(for: session) }
        case let .level(level):
            session.levels.removeFirst()
            session.levels.append(level)
        }
        if state == .listening {
            overlay.show(.listening(transcript: session.transcript, levels: session.levels))
        }
    }

    private func startDeadline(for session: Session) {
        session.deadline?.cancel()
        session.deadline = Task {
            try? await Task.sleep(for: finishTimeout)
            guard !Task.isCancelled, session === self.session else { return }
            session.speech.cancel()
            speechEnded(session, error: DictationError.speechDidNotFinish)
        }
    }

    private func speechEnded(_ session: Session, error: (any Error)?) {
        guard session === self.session else { return }
        self.session = nil
        session.deadline?.cancel()
        session.listening?.cancel()

        let raw = session.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if !raw.isEmpty {
            if state == .listening { showProcessing() }
            // A new task, because the two above are now cancelled and cleanup and delivery must not be.
            cleaning = session
            Task { await process(raw, from: session, speechError: error) }
        } else if let error {
            session.selection?.cancel()
            fail(error.localizedDescription, transcript: "")
        } else {
            session.selection?.cancel()
            state = .finished(.noSpeech)
            overlay.show(.noSpeech)
        }
    }

    private func process(_ raw: String, from session: Session, speechError: (any Error)?) async {
        var entry = HistoryEntry(id: UUID(), timestamp: session.startedAt, rawTranscript: raw)
        await save(entry)

        var text = raw
        var cleanupFailure: CleanupFailure?
        switch await cleaner.clean(raw) {
        case .skipped:
            break
        case let .cleaned(cleaned, provider):
            entry.providerName = provider
            if cleaned.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cleanupFailure = .emptyResponse
            } else {
                text = cleaned
                entry.cleanedTranscript = cleaned
            }
        case let .usedRaw(failure, provider):
            entry.providerName = provider
            cleanupFailure = failure
        }
        var workflowFailure: String?
        // Checked first, so nothing is sent to a workflow's model after Esc.
        if cleaning === session, let workflow = session.workflow {
            entry.workflowName = workflow.name
            switch await workflow.run(text) {
            case .skipped:
                break
            case let .cleaned(rewritten, _):
                text = rewritten
                entry.workflowOutput = rewritten
            case let .usedRaw(failure, _):
                workflowFailure = "\(workflow.name) failed: \(failure.message)"
            }
        }
        let selected = await session.selection?.value
        guard cleaning === session else {
            entry.errorMessage = HistoryEntry.cancelledMessage
            await save(entry)
            return
        }
        cleaning = nil
        entry.didFallbackToRaw = cleanupFailure != nil
        entry.errorMessage = speechError?.localizedDescription ?? workflowFailure ?? cleanupFailure?.message

        // Added after the models have run, so none of them sees it. History keeps only what you said.
        let output = selected.map { "\(text)\n\n\"\"\"\n\($0)\n\"\"\"" } ?? text
        let target = selected == nil ? session.target : session.stopTarget ?? session.target
        let missedSelection = session.selection != nil && selected == nil

        do {
            let result = try await delivery.deliver(output, to: target)
            if let speechError {
                fail("\(speechError.localizedDescription) Text so far: \(result.message)", transcript: text)
            } else {
                state = .finished(.delivered(result, cleanupFailure: cleanupFailure))
                var message = cleanupFailure == nil ? result.message : "Used raw transcript. \(result.message)"
                if let workflow = session.workflow, workflowFailure != nil {
                    message = "\(workflow.name) failed. \(message)"
                }
                if missedSelection { message = "No selection found. \(message)" }
                let complete = cleanupFailure == nil && workflowFailure == nil && !missedSelection
                switch result {
                case let .leftOnClipboard(reason) where reason != .copyOnly: overlay.show(.notPasted(message))
                default: overlay.show(complete ? .success(message) : .fallback(message))
                }
            }
        } catch {
            entry.errorMessage = error.localizedDescription
            fail(error.localizedDescription, transcript: text)
        }
        await save(entry)
    }

    private func showProcessing() {
        state = .processing
        overlay.show(.processing)
    }

    private func fail(_ message: String, transcript: String) {
        state = .error(message: message, transcript: transcript)
        overlay.show(.error(message))
    }

    /// A history failure must never stop the text from being delivered.
    private func save(_ entry: HistoryEntry) async {
        do {
            try await history.save(entry)
        } catch {
            logger.error("Could not write history.")
        }
    }
}

@MainActor
private final class Session {
    let speech: any SpeechSession
    let target: DeliveryTarget?
    var stopTarget: DeliveryTarget?
    var selection: Task<String?, Never>?
    let startedAt = Date.now
    var transcript = ""
    var levels: [Float]
    var workflow: ActiveWorkflow?
    var listening: Task<Void, Never>?
    var deadline: Task<Void, Never>?

    init(speech: any SpeechSession, target: DeliveryTarget?, levels: [Float]) {
        self.speech = speech
        self.target = target
        self.levels = levels
    }
}
