import Model
import Synchronization

/// One message from the UI to the render thread. Plain data only, so copying it never allocates.
struct EngineCommand: BitwiseCopyable {
    enum Kind: UInt8, BitwiseCopyable {
        case trigger, release, loadSlot, configureSlot, masterLevel, tone, stopAll
        case setPattern, play, stop, tempo, metronome
        case group, sendEffect, punch, ducking, compressor
        case ambientLayer, ambientGrains, ambientTone, ambientMaster, ambientRatio, capture
    }

    var kind: Kind
    var slot: Int32 = 0
    var value: Float = 0
    var value2: Float = 0
    var value3: Float = 0
    var samples: UnsafePointer<Float>?
    var frameCount: Int = 0
    var rate: Double = 1
    var start: Int = 0
    var mode: UInt8 = 0
    var choke: Int32 = 0
    var events: UnsafePointer<SequenceEvent>?
}

extension EngineCommand {
    /// A pad's playback settings in the form its slot takes them.
    static func configure(slot: Int, pad: Pad, frameCount: Int) -> EngineCommand {
        let start = Int(min(pad.trimStart, pad.trimEnd) * Double(frameCount))
        let end = Int(max(pad.trimStart, pad.trimEnd) * Double(frameCount))
        let mode: UInt8 = switch pad.playMode {
        case .oneShot: 0
        case .gate: 1
        case .loop: 2
        }
        return EngineCommand(kind: .configureSlot, slot: Int32(slot), frameCount: end, rate: pad.pitchRatio, start: start, mode: mode, choke: Int32(pad.chokeGroup ?? 0))
    }
}

/// A trigger in the form the render thread reads.
struct SequenceEvent: BitwiseCopyable {
    var tick: Int32
    var slot: Int32
    var velocity: Float
    var firstLoop: Int32
    /// Chance from 0 to 1 that the event plays; negative means "do what the last hit on this slot did".
    var chance: Float = 1
    var pitch: Float = 1
}

/// Lock-free single-producer, single-consumer ring buffer.
/// The UI pushes, the render thread pops; neither ever waits for the other.
final class CommandQueue: @unchecked Sendable {
    private let storage: UnsafeMutablePointer<EngineCommand>
    private let mask: Int
    private let head = Atomic<Int>(0)
    private let tail = Atomic<Int>(0)

    /// `capacity` is rounded up to a power of two.
    init(capacity: Int) {
        var size = 2
        while size < capacity { size <<= 1 }
        mask = size - 1
        storage = .allocate(capacity: size)
        storage.initialize(repeating: EngineCommand(kind: .stopAll), count: size)
    }

    deinit {
        storage.deallocate()
    }

    /// Returns false when the queue is full; the command is dropped rather than blocking.
    @discardableResult
    func push(_ command: EngineCommand) -> Bool {
        let write = tail.load(ordering: .relaxed)
        let read = head.load(ordering: .acquiring)
        guard write &- read <= mask else { return false }
        storage[write & mask] = command
        tail.store(write &+ 1, ordering: .releasing)
        return true
    }

    func pop() -> EngineCommand? {
        let read = head.load(ordering: .relaxed)
        let write = tail.load(ordering: .acquiring)
        guard read != write else { return nil }
        let command = storage[read & mask]
        head.store(read &+ 1, ordering: .releasing)
        return command
    }
}
