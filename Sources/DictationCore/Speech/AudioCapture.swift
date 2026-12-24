import AVFoundation

/// A captured buffer. It is a private copy that nothing else mutates, which makes passing it between threads safe.
struct AudioChunk: @unchecked Sendable {
    let buffer: AVAudioPCMBuffer
}

/// The microphone.
protocol AudioCapturing: Sendable {
    /// Returns at once. Chunks queue up until read, so nothing is lost while the reader is still getting ready.
    func start(onLevel: @escaping @Sendable (Float) -> Void) -> AsyncThrowingStream<AudioChunk, any Error>
    /// Releases the microphone, then ends the stream.
    func stop()
}

enum AudioCaptureError: LocalizedError {
    case noInput

    var errorDescription: String? { "No microphone is available." }
}

/// Turns samples into the 0 to 1 voice intensity that drives the waveform.
struct LevelMeter {
    private static let quiet: Float = -50
    private static let loud: Float = -12
    private(set) var level: Float = 0

    static func intensity(of samples: UnsafeBufferPointer<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        let meanSquare = samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)
        let decibels = 10 * log10(max(meanSquare, 1e-10))
        return min(max((decibels - quiet) / (loud - quiet), 0), 1)
    }

    /// Rises quickly and falls slowly, so the bars do not flicker.
    mutating func update(with intensity: Float) -> Float {
        level += (intensity - level) * (intensity > level ? 0.7 : 0.25)
        return level
    }

    /// One level for about every 1/40 s of audio, however large the buffer is.
    mutating func levels(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let data = buffer.floatChannelData else { return [] }
        let count = Int(buffer.frameLength)
        let step = max(Int(buffer.format.sampleRate / 40), 1)
        return stride(from: 0, to: count, by: step).map { start in
            let samples = UnsafeBufferPointer(start: data[0] + start, count: min(step, count - start))
            return update(with: Self.intensity(of: samples))
        }
    }
}

/// An `AVAudioEngine` input tap. All engine work happens on `queue`, so starting never blocks the main thread.
final class MicrophoneCapture: AudioCapturing, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.sanyamarya.saidclean.audio", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private var continuation: AsyncThrowingStream<AudioChunk, any Error>.Continuation?
    private var onLevel: (@Sendable (Float) -> Void)?
    private var deviceObserver: (any NSObjectProtocol)?

    func start(onLevel: @escaping @Sendable (Float) -> Void) -> AsyncThrowingStream<AudioChunk, any Error> {
        let (stream, continuation) = AsyncThrowingStream<AudioChunk, any Error>.makeStream()
        queue.async { [self] in
            self.continuation = continuation
            self.onLevel = onLevel
            // The input device changed: the engine has stopped and the old tap has the wrong format.
            self.deviceObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange, object: self.engine, queue: nil
            ) { [weak self] _ in
                guard let self else { return }
                self.queue.async { self.openInput() }
            }
            self.openInput()
        }
        return stream
    }

    func stop() {
        queue.async { self.close(throwing: nil) }
    }

    private func openInput() {
        guard let continuation, let onLevel else { return }
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        guard input.outputFormat(forBus: 0).sampleRate > 0 else {
            close(throwing: AudioCaptureError.noInput)
            return
        }
        // Built outside any actor: the tap runs on an audio thread.
        var meter = LevelMeter()
        input.installTap(onBus: 0, bufferSize: 1024, format: nil) { buffer, _ in
            for level in meter.levels(of: buffer) { onLevel(level) }
            if let copy = buffer.copy() as? AVAudioPCMBuffer { continuation.yield(AudioChunk(buffer: copy)) }
        }
        do {
            engine.prepare()
            try engine.start()
        } catch {
            close(throwing: error)
        }
    }

    private func close(throwing error: (any Error)?) {
        guard let continuation else { return }
        if let deviceObserver { NotificationCenter.default.removeObserver(deviceObserver) }
        deviceObserver = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        self.continuation = nil
        onLevel = nil
        continuation.finish(throwing: error)
    }
}

/// Converts microphone buffers to the format the analyzer asks for.
struct BufferConverter {
    let target: AVAudioFormat
    private var converter: AVAudioConverter?

    init(target: AVAudioFormat) { self.target = target }

    enum Failure: LocalizedError {
        case conversion
        var errorDescription: String? { "Could not convert the microphone audio." }
    }

    mutating func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        if buffer.format == target { return buffer }
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: target)
            converter?.primeMethod = .none
        }
        let ratio = target.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let converter, let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else {
            throw Failure.conversion
        }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            status.pointee = pending == nil ? .noDataNow : .haveData
            defer { pending = nil }
            return pending
        }
        if error != nil { throw Failure.conversion }
        return output
    }
}
