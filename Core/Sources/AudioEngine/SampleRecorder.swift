import AVFoundation
import Synchronization

/// Captures the microphone into memory while a pad is held.
@MainActor
public final class SampleRecorder {
    public private(set) var isRecording = false
    private let engine = AVAudioEngine()
    private let storage = RecordingStorage()
    private var sampleRate = 48_000.0

    public init() {}

    /// Asks for the microphone the first time it is needed, never earlier.
    public func requestPermission() async -> Bool {
        await AVAudioApplication.requestRecordPermission()
    }

    public func start() throws {
        guard !isRecording else { return }
        #if os(iOS)
        // Input becomes part of the session only now, after the user chose to record.
        // The sampler engine restarts itself when this reconfigures the route.
        try AVAudioSession.sharedInstance().setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker])
        #endif
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw EngineError.noInput }
        sampleRate = format.sampleRate
        storage.reset()
        // The throwing tap installer is imported under its refined name, with a placeholder
        // where the Objective-C error pointer sits in the middle of the argument list.
        try input.__installTap(onBus: 0, bufferSize: 1024, format: format, error: (), block: storage.makeTapBlock())
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            throw error
        }
        isRecording = true
    }

    /// Stops and returns the cleaned take, or nil when it was too short to be a sound.
    public func stop() -> SampleBuffer? {
        guard isRecording else { return nil }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        isRecording = false
        let cleaned = RecordingCleaner.clean(storage.take(), sampleRate: sampleRate)
        guard !cleaned.isEmpty else { return nil }
        return SampleBuffer(samples: cleaned, sampleRate: sampleRate)
    }
}

/// Collects tap buffers. The tap runs on a normal (not real-time) thread, so a mutex is fine here.
final class RecordingStorage: Sendable {
    private let samples = Mutex<[Float]>([])

    func reset() {
        samples.withLock { $0.removeAll(keepingCapacity: true) }
    }

    func take() -> [Float] {
        samples.withLock { $0 }
    }

    /// Built outside any actor so the block carries no isolation onto the audio tap thread.
    func makeTapBlock() -> AVAudioNodeTapBlock {
        { [self] buffer, _ in
            guard let channels = buffer.floatChannelData else { return }
            let chunk = UnsafeBufferPointer(start: channels[0], count: Int(buffer.frameLength))
            samples.withLock { $0.append(contentsOf: chunk) }
        }
    }
}

/// Makes a raw take usable: drops the silence before the sound and brings it up to level.
public enum RecordingCleaner {
    public static let minimumDuration = 0.1

    public static func clean(_ samples: [Float], sampleRate: Double) -> [Float] {
        let threshold: Float = 0.02
        guard let first = samples.firstIndex(where: { abs($0) > threshold }) else { return [] }
        // Keep a few milliseconds before the attack so it is not clipped.
        let start = max(0, first - Int(sampleRate * 0.003))
        var trimmed = Array(samples[start...])
        guard Double(trimmed.count) >= minimumDuration * sampleRate else { return [] }
        let peak = trimmed.reduce(Float(0)) { max($0, abs($1)) }
        let gain = peak > 0 ? min(8, 0.9 / peak) : 1
        let fade = min(trimmed.count, Int(sampleRate * 0.005))
        for index in trimmed.indices {
            let remaining = trimmed.count - index
            trimmed[index] *= gain * (remaining < fade ? Float(remaining) / Float(fade) : 1)
        }
        return trimmed
    }
}
