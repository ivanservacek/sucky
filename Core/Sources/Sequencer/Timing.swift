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

    public init(tick: Int, slot: Int, velocity: Float, firstLoop: Int = 0) {
        self.tick = tick
        self.slot = slot
        self.velocity = velocity
        self.firstLoop = firstLoop
    }
}

/// Flattens the patterns of all groups into one sorted list of triggers.
public enum PatternCompiler {
    /// Shorter patterns repeat until the longest one ends.
    public static func compile(_ project: Project, swing: Double) -> (events: [ScheduledEvent], lengthInTicks: Int) {
        let length = project.patterns.map(\.lengthInTicks).max() ?? Pattern.ticksPerBar
        var events: [ScheduledEvent] = []
        for pattern in project.patterns {
            let groupOffset = (GroupID.allCases.firstIndex(of: pattern.group) ?? 0) * PadGroup.padCount
            var start = 0
            while start < length {
                for note in pattern.notes where note.tick < pattern.lengthInTicks {
                    let tick = start + note.tick + Swing.offset(forTick: note.tick, amount: swing)
                    guard tick < length else { continue }
                    events.append(ScheduledEvent(tick: tick, slot: groupOffset + note.pad, velocity: Float(note.velocity)))
                }
                start += pattern.lengthInTicks
            }
        }
        events.sort { ($0.tick, $0.slot) < ($1.tick, $1.slot) }
        return (events, length)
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
