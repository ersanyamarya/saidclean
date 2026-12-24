import AVFoundation
import Carbon.HIToolbox
import Testing
@testable import DictationCore

struct LevelAndConversionTests {
    private func buffer(amplitude: Float, rate: Double = 48_000, frames: AVAudioFrameCount = 4_800) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        for index in 0..<Int(frames) { buffer.floatChannelData![0][index] = amplitude }
        return buffer
    }

    @Test func silenceIsZeroAndLoudIsOne() throws {
        var meter = LevelMeter()
        #expect(meter.levels(of: try buffer(amplitude: 0)).allSatisfy { $0 == 0 })
        let loud = meter.levels(of: try buffer(amplitude: 0.8))
        #expect(loud.count == 4)
        #expect(try #require(loud.last) > 0.95)
    }

    @Test func levelFallsSlowerThanItRises() {
        var meter = LevelMeter()
        #expect(abs(meter.update(with: 1) - 0.7) < 0.001)
        #expect(abs(meter.update(with: 0) - 0.525) < 0.001)
    }

    @Test func convertsToTheAnalyzerFormat() throws {
        let target = try #require(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: false))
        var converter = BufferConverter(target: target)
        let output = try converter.convert(try buffer(amplitude: 0.5))
        #expect(output.format == target)
        var total = Int(output.frameLength)
        #expect(total > 0, "first: \(total)")
        for _ in 0..<9 { total += Int(try converter.convert(try buffer(amplitude: 0.5)).frameLength) }
        // The resampler holds a little back, but only once: it does not grow with the number of buffers.
        #expect(abs(total - 16_000) <= 400, "ten buffers gave \(total)")
    }
}

struct TranscriptAssemblerTests {
    @Test func finalTextReplacesTheGuess() {
        var assembler = TranscriptAssembler()
        #expect(assembler.apply(SpeechResult(text: "Helo", isFinal: false)) == "Helo")
        #expect(assembler.apply(SpeechResult(text: "Hello.", isFinal: true)) == "Hello.")
        #expect(assembler.apply(SpeechResult(text: " Wor", isFinal: false)) == "Hello. Wor")
        #expect(assembler.apply(SpeechResult(text: " World.", isFinal: true)) == "Hello. World.")
    }
}

private final class FakeAudio: AudioCapturing, @unchecked Sendable {
    var continuation: AsyncThrowingStream<AudioChunk, any Error>.Continuation?
    var starts = 0
    var stops = 0

    func start(onLevel: @escaping @Sendable (Float) -> Void) -> AsyncThrowingStream<AudioChunk, any Error> {
        starts += 1
        let (stream, continuation) = AsyncThrowingStream<AudioChunk, any Error>.makeStream()
        self.continuation = continuation
        onLevel(0.5)
        return stream
    }

    func stop() {
        stops += 1
        continuation?.finish()
    }
}

/// Says one last word once the audio has ended.
private struct FakeRecognizer: SpeechRecognizing {
    func results(for audio: AsyncThrowingStream<AudioChunk, any Error>) -> AsyncThrowingStream<SpeechResult, any Error> {
        AsyncThrowingStream { continuation in
            _ = Task {
                continuation.yield(SpeechResult(text: "first", isFinal: true))
                for try await _ in audio {}
                continuation.yield(SpeechResult(text: " last", isFinal: true))
                continuation.finish()
            }
        }
    }
}

@MainActor
struct SpeechSessionTests {
    private func service(_ audio: FakeAudio, access: MicrophoneAccess, grants: Bool = false) -> SpeechService {
        SpeechService(
            makeAudio: { audio },
            recognizer: FakeRecognizer(),
            authorization: MicrophoneAuthorization(status: { access }, request: { grants }),
            tail: .zero
        )
    }

    @Test func captureStartsAtOnceAndTheLastWordArrivesAfterStop() async throws {
        let audio = FakeAudio()
        let session = service(audio, access: .granted).startSession()
        #expect(audio.starts == 1)
        session.finish()
        var transcripts: [String] = []
        for try await event in session.events {
            if case let .transcript(text) = event { transcripts.append(text) }
        }
        #expect(transcripts.last == "first last")
        #expect(audio.stops >= 1)
    }

    @Test func deniedMicrophoneFailsWithoutRecording() async {
        let audio = FakeAudio()
        let session = service(audio, access: .denied).startSession()
        await #expect(throws: SpeechServiceError.self) {
            for try await _ in session.events {}
        }
        #expect(audio.starts == 0)
    }
}

private actor FakeAssets: SpeechAssetSystem {
    var installed = false
    let fails: Bool
    init(fails: Bool) { self.fails = fails }

    func check() -> SpeechAssetCheck { installed ? .installed : .needsDownload }
    func download(progress: @escaping @Sendable (Double) -> Void) throws {
        if fails { throw CocoaError(.fileWriteOutOfSpace) }
        installed = true
    }
}

@MainActor
struct SpeechAssetServiceTests {
    @Test func downloadsWhatIsMissing() async {
        let service = SpeechAssetService(system: FakeAssets(fails: false))
        await service.prepare()
        #expect(service.state == .ready)
    }

    @Test func reportsAFailedDownload() async {
        let service = SpeechAssetService(system: FakeAssets(fails: true))
        await service.prepare()
        guard case .failed = service.state else {
            Issue.record("Expected a failure, got \(service.state)")
            return
        }
    }
}

@MainActor
private final class FakeRegistrar: HotkeyRegistering {
    var onEvent: ((Bool) -> Void)?
    var rejected: Hotkey?
    var active: [Int: Hotkey] = [:]
    private var next = 0

    func register(_ hotkey: Hotkey) throws -> Int {
        if hotkey == rejected { throw HotkeyRegistrationError(status: -9878) }
        next += 1
        active[next] = hotkey
        return next
    }

    func unregister(_ handle: Int) { active[handle] = nil }
}

@MainActor
struct HotkeyServiceTests {
    private let other = Hotkey(keyCode: 2, modifiers: UInt32(cmdKey | shiftKey), keyName: "D")

    private func make(_ registrar: FakeRegistrar, suite: String, events: @escaping (Bool) -> Void = { _ in }) throws -> HotkeyService {
        let defaults = try #require(UserDefaults(suiteName: suite))
        return HotkeyService(registrar: registrar, defaults: defaults, onPress: { events(true) }, onRelease: { events(false) })
    }

    @Test func defaultsToOptionSpaceAndForwardsBothEvents() throws {
        let suite = "saidclean.tests.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let registrar = FakeRegistrar()
        var events: [Bool] = []
        let service = try make(registrar, suite: suite) { events.append($0) }
        service.start()
        registrar.onEvent?(true)
        registrar.onEvent?(false)
        #expect(service.hotkey.label == "⌥Space")
        #expect(events == [true, false])
    }

    @Test func keepsTheOldShortcutWhenTheNewOneFails() throws {
        let suite = "saidclean.tests.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let registrar = FakeRegistrar()
        registrar.rejected = other
        let service = try make(registrar, suite: suite)
        service.start()
        service.change(to: other)
        #expect(service.hotkey == .default)
        #expect(Array(registrar.active.values) == [.default])
        #expect(service.errorMessage != nil)
    }

    @Test func savesANewShortcutAndRejectsOneWithoutAModifier() throws {
        let suite = "saidclean.tests.\(UUID())"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let registrar = FakeRegistrar()
        let service = try make(registrar, suite: suite)
        service.start()
        service.change(to: Hotkey(keyCode: 2, modifiers: UInt32(shiftKey), keyName: "D"))
        #expect(service.hotkey == .default)
        service.change(to: other)
        #expect(Array(registrar.active.values) == [other])
        #expect(try make(FakeRegistrar(), suite: suite).hotkey == other)
    }
}
