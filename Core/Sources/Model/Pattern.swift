import Foundation

/// One hit in a pattern.
public struct Note: Codable, Sendable, Hashable {
    /// Position from the start of the pattern, in ticks.
    public var tick: Int
    /// Index of the pad that plays, 0 through 11.
    public var pad: Int
    public var velocity: Double

    public init(tick: Int, pad: Int, velocity: Double = 1) {
        self.tick = tick
        self.pad = pad
        self.velocity = velocity
    }
}

/// A sequence of notes for one group, in 4/4.
public struct Pattern: Codable, Sendable, Hashable, Identifiable {
    public static let barRange = 1...99
    public static let ticksPerBeat = 96
    /// One sixteenth note.
    public static let ticksPerStep = 24
    public static let ticksPerBar = ticksPerBeat * 4

    public var id: UUID
    public var group: GroupID
    /// Length in bars, always within `barRange`.
    public var bars: Int {
        didSet { bars = Self.clamp(bars) }
    }
    public var notes: [Note]

    public var lengthInTicks: Int { bars * Self.ticksPerBar }
    public var stepCount: Int { lengthInTicks / Self.ticksPerStep }

    public init(id: UUID = UUID(), group: GroupID, bars: Int = 1, notes: [Note] = []) {
        self.id = id
        self.group = group
        self.bars = Self.clamp(bars)
        self.notes = notes
    }

    /// Adds a note, replacing one already on the same pad at the same tick.
    public mutating func add(_ note: Note) {
        notes.removeAll { $0.tick == note.tick && $0.pad == note.pad }
        notes.append(note)
    }

    public func hasNote(step: Int, pad: Int) -> Bool {
        notes.contains { $0.pad == pad && $0.tick / Self.ticksPerStep == step }
    }

    /// Turns a sixteenth-note step on or off for a pad.
    public mutating func toggle(step: Int, pad: Int) {
        if hasNote(step: step, pad: pad) {
            notes.removeAll { $0.pad == pad && $0.tick / Self.ticksPerStep == step }
        } else {
            add(Note(tick: step * Self.ticksPerStep, pad: pad))
        }
    }

    private static func clamp(_ bars: Int) -> Int {
        min(max(bars, barRange.lowerBound), barRange.upperBound)
    }
}
