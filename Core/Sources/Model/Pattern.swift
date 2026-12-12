import Foundation

/// One hit in a pattern.
public struct Note: Codable, Sendable, Hashable {
    public static let ratchetRange = 1...4
    public static let pitchRange = -12...12

    /// Position from the start of the pattern, in ticks.
    public var tick: Int
    /// Index of the pad that plays, 0 through 11.
    public var pad: Int
    public var velocity: Double
    /// Chance from 0 to 1 that the note plays on a given pass.
    public var probability: Double
    /// How many times the note plays within its step.
    public var ratchet: Int
    /// Semitones added to the pad's own pitch for this note only.
    public var pitch: Int

    public init(tick: Int, pad: Int, velocity: Double = 1, probability: Double = 1, ratchet: Int = 1, pitch: Int = 0) {
        self.tick = tick
        self.pad = pad
        self.velocity = velocity
        self.probability = probability
        self.ratchet = ratchet
        self.pitch = pitch
    }

    /// Notes saved before step locks existed load with the locks off.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        tick = try container.decode(Int.self, forKey: .tick)
        pad = try container.decode(Int.self, forKey: .pad)
        velocity = try container.decodeIfPresent(Double.self, forKey: .velocity) ?? 1
        probability = try container.decodeIfPresent(Double.self, forKey: .probability) ?? 1
        ratchet = try container.decodeIfPresent(Int.self, forKey: .ratchet) ?? 1
        pitch = try container.decodeIfPresent(Int.self, forKey: .pitch) ?? 0
    }

    /// The playback speed the pitch lock asks for.
    public var pitchRatio: Double {
        pow(2, Double(pitch) / 12)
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
    /// Pads whose track loops early, by pad index, in steps. Tracks of different
    /// lengths drift against each other.
    public var trackSteps: [Int: Int]

    public var lengthInTicks: Int { bars * Self.ticksPerBar }
    public var stepCount: Int { lengthInTicks / Self.ticksPerStep }

    public init(id: UUID = UUID(), group: GroupID, bars: Int = 1, notes: [Note] = []) {
        self.id = id
        self.group = group
        self.bars = Self.clamp(bars)
        self.notes = notes
        self.trackSteps = [:]
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        group = try container.decode(GroupID.self, forKey: .group)
        bars = Self.clamp(try container.decode(Int.self, forKey: .bars))
        notes = try container.decodeIfPresent([Note].self, forKey: .notes) ?? []
        trackSteps = try container.decodeIfPresent([Int: Int].self, forKey: .trackSteps) ?? [:]
    }

    /// How many steps a pad's track runs before it starts over.
    public func steps(forPad pad: Int) -> Int {
        min(stepCount, max(1, trackSteps[pad] ?? stepCount))
    }

    public mutating func setSteps(_ steps: Int, forPad pad: Int) {
        let clamped = min(stepCount, max(1, steps))
        trackSteps[pad] = clamped == stepCount ? nil : clamped
    }

    /// Changes the length. A longer pattern repeats what was there, so it sounds the same
    /// until the new bars are edited. A shorter one keeps the notes past its end, silent,
    /// so growing again brings them back.
    public mutating func setBars(_ newBars: Int) {
        let oldLength = lengthInTicks
        let oldSteps = stepCount
        bars = newBars
        // Tracks that ran the whole pattern keep doing so; `trackSteps` only holds shorter ones.
        trackSteps = trackSteps.filter { $0.value < min(oldSteps, stepCount) }
        guard lengthInTicks > oldLength, !notes.contains(where: { $0.tick >= oldLength }) else { return }
        let first = notes
        var start = oldLength
        while start < lengthInTicks {
            for var note in first where start + note.tick < lengthInTicks {
                note.tick += start
                notes.append(note)
            }
            start += oldLength
        }
    }

    /// How far a step's note sits behind the grid, in ticks.
    public static let nudgeRange = 0...(ticksPerStep / 2)

    public func note(step: Int, pad: Int) -> Note? {
        notes.first { $0.pad == pad && $0.tick / Self.ticksPerStep == step }
    }

    /// Changes the note on a step, switching the step on first when it is empty.
    public mutating func editNote(step: Int, pad: Int, _ change: (inout Note) -> Void) {
        if let index = notes.firstIndex(where: { $0.pad == pad && $0.tick / Self.ticksPerStep == step }) {
            change(&notes[index])
        } else {
            var note = Note(tick: step * Self.ticksPerStep, pad: pad)
            change(&note)
            notes.append(note)
        }
    }

    /// Rewrites a pad's track so exactly the given steps are on. Steps that stay on keep their locks.
    public mutating func setTrack(pad: Int, steps: [Bool]) {
        for (step, isOn) in steps.enumerated() {
            if isOn, !hasNote(step: step, pad: pad) {
                add(Note(tick: step * Self.ticksPerStep, pad: pad))
            } else if !isOn {
                notes.removeAll { $0.pad == pad && $0.tick / Self.ticksPerStep == step }
            }
        }
    }

    /// Moves every note on a pad's track later by `steps`, wrapping at the track length.
    public mutating func rotateTrack(pad: Int, by steps: Int) {
        let length = self.steps(forPad: pad) * Self.ticksPerStep
        for index in notes.indices where notes[index].pad == pad && notes[index].tick < length {
            let moved = notes[index].tick + steps * Self.ticksPerStep
            notes[index].tick = ((moved % length) + length) % length
        }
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
