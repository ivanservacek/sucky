/// Tempo in beats per minute, always inside the supported range.
public struct Tempo: Codable, Sendable, Hashable {
    public static let range = 40.0...300.0

    public var bpm: Double {
        didSet { bpm = Self.clamp(bpm) }
    }

    public init(bpm: Double) {
        self.bpm = Self.clamp(bpm)
    }

    /// Length of one quarter note in seconds.
    public var beatDuration: Double { 60.0 / bpm }

    private static func clamp(_ bpm: Double) -> Double {
        min(max(bpm, range.lowerBound), range.upperBound)
    }
}
