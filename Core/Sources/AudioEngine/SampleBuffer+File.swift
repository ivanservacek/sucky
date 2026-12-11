import AVFoundation

extension SampleBuffer {
    /// Longest file the sampler loads onto a pad.
    public static let maximumImportDuration = 60.0

    /// Reads an audio file, mixed down to mono.
    public convenience init(contentsOf url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let limit = AVAudioFrameCount(min(Double(file.length), format.sampleRate * Self.maximumImportDuration))
        guard limit > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: limit) else {
            throw EngineError.unsupportedFormat
        }
        try file.read(into: buffer, frameCount: limit)
        guard let channels = buffer.floatChannelData else { throw EngineError.unsupportedFormat }
        let frames = Int(buffer.frameLength)
        let channelCount = Int(format.channelCount)
        var mono = [Float](repeating: 0, count: frames)
        for channel in 0..<channelCount {
            for frame in 0..<frames {
                mono[frame] += channels[channel][frame] / Float(channelCount)
            }
        }
        self.init(samples: mono, sampleRate: format.sampleRate)
    }

    /// Loudest value in each of `count` equal stretches, for drawing a waveform.
    public func peaks(count: Int) -> [Float] {
        guard count > 0, frameCount > 0 else { return [] }
        return (0..<count).map { bucket in
            let start = bucket * frameCount / count
            let end = max(start + 1, (bucket + 1) * frameCount / count)
            var peak: Float = 0
            for frame in start..<min(end, frameCount) {
                peak = max(peak, abs(samples[frame]))
            }
            return peak
        }
    }
}
