/// Mono audio held in memory that never moves, so the render thread can read it without locking.
public final class SampleBuffer: @unchecked Sendable {
    public let frameCount: Int
    public let sampleRate: Double
    let samples: UnsafeMutablePointer<Float>

    public init(samples source: [Float], sampleRate: Double) {
        frameCount = source.count
        self.sampleRate = sampleRate
        samples = .allocate(capacity: max(1, source.count))
        samples.initialize(repeating: 0, count: max(1, source.count))
        source.withUnsafeBufferPointer { buffer in
            if let base = buffer.baseAddress {
                samples.update(from: base, count: source.count)
            }
        }
    }

    /// A copy of the audio, for saving to disk.
    public func copySamples() -> [Float] {
        Array(UnsafeBufferPointer(start: samples, count: frameCount))
    }

    deinit {
        samples.deallocate()
    }
}
