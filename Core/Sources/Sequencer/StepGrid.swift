import Model

/// Converts between musical positions and sample time for a 4/4 grid.
public struct StepGrid: Sendable, Hashable {
    public static let beatsPerBar = 4
    public static let stepsPerBeat = 4

    public var tempo: Tempo
    public var sampleRate: Double

    public init(tempo: Tempo, sampleRate: Double) {
        self.tempo = tempo
        self.sampleRate = sampleRate
    }

    /// Length of one sixteenth-note step in sample frames.
    public var framesPerStep: Double {
        tempo.beatDuration * sampleRate / Double(Self.stepsPerBeat)
    }

    /// Number of sixteenth-note steps in a pattern.
    public func stepCount(for pattern: Pattern) -> Int {
        pattern.bars * Self.beatsPerBar * Self.stepsPerBeat
    }
}
