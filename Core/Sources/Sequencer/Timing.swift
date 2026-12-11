import Model

/// Snaps a played position to the grid, so loose playing still lands in time.
public enum Quantize {
    /// The nearest multiple of `grid`, wrapped into a pattern of `length` ticks.
    public static func snap(tick: Int, grid: Int = Pattern.ticksPerStep, length: Int) -> Int {
        guard grid > 0, length > 0 else { return tick }
        let snapped = Int((Double(tick) / Double(grid)).rounded()) * grid
        return ((snapped % length) + length) % length
    }
}

/// Delays every second sixteenth note to make a pattern shuffle.
public enum Swing {
    /// Ticks to add to a note at `tick`. `amount` runs from 0 (straight) to 1 (hard shuffle).
    public static func offset(forTick tick: Int, amount: Double) -> Int {
        let step = tick / Pattern.ticksPerStep
        guard step % 2 == 1 else { return 0 }
        return Int((min(1, max(0, amount)) * Double(Pattern.ticksPerStep) * 0.5).rounded())
    }
}

/// One trigger the engine plays at an exact tick.
public struct ScheduledEvent: Sendable, Hashable {
    public var tick: Int
    public var slot: Int
    public var velocity: Float
    /// The event stays silent until the loop counter reaches this value.
    public var firstLoop: Int
    /// Chance from 0 to 1 that the event plays on a given pass.
    public var chance: Float
    /// Playback speed multiplier from a pitch lock.
    public var pitch: Float
    /// A repeat within a step: it plays only when the hit before it on the same slot did.
    public var followsPrevious: Bool

    public init(tick: Int, slot: Int, velocity: Float, firstLoop: Int = 0, chance: Float = 1, pitch: Float = 1, followsPrevious: Bool = false) {
        self.tick = tick
        self.slot = slot
        self.velocity = velocity
        self.firstLoop = firstLoop
        self.chance = chance
        self.pitch = pitch
        self.followsPrevious = followsPrevious
    }
}

/// Spreads hits as evenly as possible over a number of steps.
public enum Euclid {
    public static func pattern(hits: Int, steps: Int, rotation: Int = 0) -> [Bool] {
        guard steps > 0 else { return [] }
        let count = min(max(0, hits), steps)
        return (0..<steps).map { step in
            let index = (((step - rotation) % steps) + steps) % steps
            return (index * count) % steps < count
        }
    }
}

/// Flattens the patterns of all groups into one sorted list of triggers.
public enum PatternCompiler {
    /// Tracks of different lengths only line up again after a long time; the loop is cut here.
    public static let maximumBars = 64

    /// The current scene as one loop, or in song mode every scene that has notes, in order.
    public static func compile(_ project: Project, swing: Double) -> (events: [ScheduledEvent], lengthInTicks: Int) {
        let chain = (0..<Project.sceneCount).filter { project.sceneHasNotes($0) }
        guard project.songMode, chain.count > 1 else {
            return compile(project.patterns(inScene: project.currentScene), swing: swing)
        }
        var events: [ScheduledEvent] = []
        var start = 0
        for scene in chain {
            let part = compile(project.patterns(inScene: scene), swing: swing)
            events += part.events.map { event in
                var moved = event
                moved.tick += start
                return moved
            }
            start += part.lengthInTicks
        }
        return (events, start)
    }

    /// Every track repeats until all of them line up again, or until `maximumBars`.
    public static func compile(_ patterns: [Pattern], swing: Double) -> (events: [ScheduledEvent], lengthInTicks: Int) {
        let limit = maximumBars * Pattern.ticksPerBar
        var length = Pattern.ticksPerBar
        for pattern in patterns {
            length = commonMultiple(length, pattern.lengthInTicks, limit: limit)
            for pad in Set(pattern.notes.map(\.pad)) {
                length = commonMultiple(length, pattern.steps(forPad: pad) * Pattern.ticksPerStep, limit: limit)
            }
        }
        var events: [ScheduledEvent] = []
        for pattern in patterns {
            let groupOffset = (GroupID.allCases.firstIndex(of: pattern.group) ?? 0) * PadGroup.padCount
            for note in pattern.notes {
                let period = pattern.steps(forPad: note.pad) * Pattern.ticksPerStep
                guard note.tick < period else { continue }
                let repeats = min(max(note.ratchet, Note.ratchetRange.lowerBound), Note.ratchetRange.upperBound)
                let offset = note.tick + Swing.offset(forTick: note.tick, amount: swing)
                var start = 0
                while start < length {
                    for hit in 0..<repeats {
                        let tick = start + offset + hit * Pattern.ticksPerStep / repeats
                        guard tick < length else { continue }
                        events.append(ScheduledEvent(
                            tick: tick,
                            slot: groupOffset + note.pad,
                            velocity: Float(note.velocity),
                            chance: Float(note.probability),
                            pitch: Float(note.pitchRatio),
                            followsPrevious: hit > 0
                        ))
                    }
                    start += period
                }
            }
        }
        events.sort { ($0.tick, $0.slot) < ($1.tick, $1.slot) }
        return (events, length)
    }

    /// The least common multiple, or `limit` when the two only meet beyond it.
    private static func commonMultiple(_ a: Int, _ b: Int, limit: Int) -> Int {
        guard a > 0, b > 0 else { return max(a, b) }
        var x = a
        var y = b
        while y != 0 { (x, y) = (y, x % y) }
        let multiple = a / x * b
        return multiple > limit ? limit : multiple
    }
}

/// Snapshot history: every destructive action can be taken back and redone.
public struct UndoStack<State: Equatable>: Sendable where State: Sendable {
    private var past: [State] = []
    private var future: [State] = []
    private let limit: Int

    public init(limit: Int = 100) {
        self.limit = limit
    }

    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }

    /// Call with the state as it is before a change.
    public mutating func record(_ state: State) {
        guard past.last != state else { return }
        past.append(state)
        if past.count > limit { past.removeFirst() }
        future.removeAll()
    }

    public mutating func undo(current: State) -> State? {
        guard let previous = past.popLast() else { return nil }
        future.append(current)
        return previous
    }

    public mutating func redo(current: State) -> State? {
        guard let next = future.popLast() else { return nil }
        past.append(current)
        return next
    }
}
