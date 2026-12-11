import AVFoundation
import Model
import Sequencer

/// The app-facing sampler. Owns the audio graph and forwards every change to the render
/// thread through a lock-free queue, so the UI never blocks audio and audio never blocks the UI.
@MainActor
public final class SamplerEngine {
    /// One slot per pad: four groups of twelve.
    public static let slotCount = GroupID.allCases.count * PadGroup.padCount

    public private(set) var isRunning = false
    private let engine = AVAudioEngine()
    private var core: RenderCore?
    private var sourceNode: AVAudioSourceNode?
    /// Keeps every buffer the render thread may still read alive until the engine goes away.
    private var loaded: [SampleBuffer] = []
    private var pending: [EngineCommand] = []
    private var configurationChanges: Task<Void, Never>?
    private var frameCounts: [Int: Int] = [:]
    private var tables: [EventTable] = []

    /// Set for an engine that renders to memory instead of the speaker.
    private var offlineSampleRate: Double?

    public init() {}

    /// An engine that never touches the audio hardware. Set it up like the live one,
    /// then call `renderOffline(frames:)` to get what it would have played.
    public init(offlineSampleRate: Double) {
        self.offlineSampleRate = offlineSampleRate
        var configuration = EngineConfiguration.default
        configuration.sampleRate = offlineSampleRate
        core = RenderCore(configuration: configuration, slotCount: Self.slotCount)
    }

    /// Runs the render code as fast as the processor allows and returns both channels.
    public func renderOffline(frames: Int) async -> (left: [Float], right: [Float]) {
        guard let core, frames > 0 else { return ([], []) }
        return await Self.render(core, frames: frames)
    }

    @concurrent
    private nonisolated static func render(_ core: RenderCore, frames: Int) async -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { leftBuffer in
            right.withUnsafeMutableBufferPointer { rightBuffer in
                guard let leftBase = leftBuffer.baseAddress, let rightBase = rightBuffer.baseAddress else { return }
                var offset = 0
                // The same block size a device asks for, so timing matches live playback.
                while offset < frames {
                    let count = min(512, frames - offset)
                    core.process(frameCount: count, left: leftBase + offset, right: rightBase + offset)
                    offset += count
                }
            }
        }
        return (left, right)
    }

    public static func slot(group: GroupID, pad: Int) -> Int {
        (GroupID.allCases.firstIndex(of: group) ?? 0) * PadGroup.padCount + pad
    }

    /// The sample rate samples should be rendered at; valid after `start()`.
    public var sampleRate: Double {
        if let offlineSampleRate { return offlineSampleRate }
        return engine.outputNode.outputFormat(forBus: 0).sampleRate
    }

    public func start() throws {
        guard !isRunning else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // Playback only: asking for input here would raise the microphone prompt at launch.
        // The recorder switches the category when the user first records.
        try session.setCategory(.playback, mode: .default)
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)
        #endif
        let rate = sampleRate > 0 ? sampleRate : EngineConfiguration.default.sampleRate
        var configuration = EngineConfiguration.default
        configuration.sampleRate = rate
        let core = RenderCore(configuration: configuration, slotCount: Self.slotCount)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else {
            throw EngineError.unsupportedFormat
        }
        let node = AVAudioSourceNode(format: format, renderBlock: core.makeRenderBlock())
        engine.attach(node)
        try engine.connectNode(node, to: engine.mainMixerNode, format: format)
        try engine.start()
        self.core = core
        sourceNode = node
        isRunning = true
        configurationChanges = Task { [weak self] in
            // Route changes (headphones, a recording starting) stop the engine; bring it back.
            for await _ in NotificationCenter.default.notifications(named: .AVAudioEngineConfigurationChange).map({ _ in () }) {
                guard let self else { return }
                if !self.engine.isRunning { try? self.engine.start() }
            }
        }
        pending.forEach { core.queue.push($0) }
        pending.removeAll()
    }

    /// Empties a slot so its pad is silent.
    public func unload(slot: Int) {
        frameCounts[slot] = nil
        send(EngineCommand(kind: .loadSlot, slot: Int32(slot)))
    }

    public func load(_ buffer: SampleBuffer, slot: Int) {
        loaded.append(buffer)
        frameCounts[slot] = buffer.frameCount
        let rate = sampleRate > 0 ? buffer.sampleRate / sampleRate : 1
        send(EngineCommand(kind: .loadSlot, slot: Int32(slot), samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount, rate: rate))
    }

    /// Applies a pad's playback settings to its slot.
    public func configure(slot: Int, pad: Pad) {
        guard let frameCount = frameCounts[slot] else { return }
        let start = Int(min(pad.trimStart, pad.trimEnd) * Double(frameCount))
        let end = Int(max(pad.trimStart, pad.trimEnd) * Double(frameCount))
        let mode: UInt8 = switch pad.playMode {
        case .oneShot: 0
        case .gate: 1
        case .loop: 2
        }
        send(EngineCommand(kind: .configureSlot, slot: Int32(slot), frameCount: end, rate: pad.pitchRatio, start: start, mode: mode, choke: Int32(pad.chokeGroup ?? 0)))
    }

    /// Tells the slot the pad was let go; gate and loop sounds stop.
    public func release(slot: Int) {
        send(EngineCommand(kind: .release, slot: Int32(slot)))
    }

    /// - Parameter pitchRatio: Extra playback speed for this hit only, used by keys mode.
    public func trigger(slot: Int, velocity: Float = 1, pitchRatio: Double = 1) {
        send(EngineCommand(kind: .trigger, slot: Int32(slot), value: velocity, rate: pitchRatio))
    }

    // MARK: Mixer and effects

    /// Sets one group's bus. `filter` runs from 0 (closed) to 1 (open).
    public func setGroup(_ index: Int, level: Double, pitchRatio: Double, filter: Double, send: Double) {
        self.send(EngineCommand(kind: .group, slot: Int32(index), value: Float(level), value2: Float(send), value3: Float(filter), rate: pitchRatio))
    }

    /// 0 delay, 1 reverb, 2 drive, 3 chorus.
    public func setSendEffect(_ index: Int) {
        send(EngineCommand(kind: .sendEffect, mode: UInt8(clamping: index)))
    }

    /// Holds a punch-in effect on the whole mix: 1 stutter, 2 loop repeat, 3 filter sweep,
    /// 4 tape stop, 5 pitch dive. Nil lets go.
    public func setPunch(_ index: Int?) {
        send(EngineCommand(kind: .punch, mode: UInt8(clamping: index ?? 0)))
    }

    public func setDucking(_ isOn: Bool) {
        send(EngineCommand(kind: .ducking, mode: isOn ? 1 : 0))
    }

    public func setCompressor(_ isOn: Bool) {
        send(EngineCommand(kind: .compressor, mode: isOn ? 1 : 0))
    }

    public func setMasterLevel(_ level: Double) {
        send(EngineCommand(kind: .masterLevel, value: Float(level)))
    }

    public func setTone(_ tone: Double) {
        send(EngineCommand(kind: .tone, value: Float(tone)))
    }

    // MARK: Dark Ambient

    /// Freezes a slot's sample into one of the four drone layers. A nil slot empties the layer.
    public func setAmbientLayer(_ layer: Int, slot: Int?, gain: Double, pitchRatio: Double) {
        send(EngineCommand(kind: .ambientLayer, slot: Int32(layer), value: Float(gain), rate: pitchRatio, start: slot ?? -1))
    }

    /// - Parameters:
    ///   - size: Grain length in seconds.
    ///   - density: Grains per second in each layer.
    public func setAmbientGrains(size: Double, density: Double, spray: Double, reverse: Double) {
        send(EngineCommand(kind: .ambientGrains, value: Float(size), value2: Float(density), value3: Float(spray), rate: reverse))
    }

    public func setAmbientTone(drift: Double, shimmer: Double, sub: Double, space: Double) {
        send(EngineCommand(kind: .ambientTone, value: Float(drift), value2: Float(shimmer), value3: Float(sub), rate: space))
    }

    /// Fades the whole ambient mode in or out.
    public func setAmbientMaster(_ gain: Double, fadeSeconds: Double) {
        send(EngineCommand(kind: .ambientMaster, value: Float(gain), rate: fadeSeconds))
    }

    /// The pitch ratios grains may jump to: the notes of the locked scale.
    public func setAmbientScale(_ ratios: [Double]) {
        let limited = Array(ratios.prefix(AmbientEngine.maximumRatios))
        for (index, ratio) in limited.enumerated() {
            send(EngineCommand(kind: .ambientRatio, slot: Int32(index), rate: ratio, mode: UInt8(limited.count)))
        }
    }

    // MARK: Resampling

    /// Records the engine's own output for `seconds`, to be collected with `takeCapture()`.
    public func startCapture(seconds: Double) {
        let frames = Int(min(seconds, RenderCore.maximumCaptureSeconds) * sampleRate)
        send(EngineCommand(kind: .capture, frameCount: frames))
    }

    /// The finished capture, once. Nil while it is still recording.
    public func takeCapture() -> SampleBuffer? {
        guard let core else { return nil }
        let frames = core.capturedFrames.load(ordering: .acquiring)
        guard frames > 0 else { return nil }
        // The render thread stopped writing before it published the count.
        let samples = Array(UnsafeBufferPointer(start: core.captureBuffer, count: frames))
        core.capturedFrames.store(0, ordering: .releasing)
        return SampleBuffer(samples: samples, sampleRate: sampleRate)
    }

    // MARK: Sequencer

    /// Replaces what the sequencer plays. Safe while playing.
    public func setPattern(_ events: [ScheduledEvent], lengthInTicks: Int) {
        let table = EventTable(events)
        tables.append(table)
        // The render thread only ever reads the newest table it was sent.
        if tables.count > 8 { tables.removeFirst() }
        send(EngineCommand(kind: .setPattern, frameCount: table.count, start: lengthInTicks, events: UnsafePointer(table.events)))
    }

    /// Starts the transport. A negative tick plays a count-in first.
    public func play(fromTick tick: Int = 0) {
        send(EngineCommand(kind: .play, start: tick))
    }

    public func stop() {
        send(EngineCommand(kind: .stop))
    }

    public func setTempo(_ bpm: Double) {
        send(EngineCommand(kind: .tempo, rate: bpm))
    }

    public func setMetronome(_ isOn: Bool) {
        send(EngineCommand(kind: .metronome, mode: isOn ? 1 : 0))
    }

    /// Where the playhead is, or nil when stopped. Negative during the count-in.
    public var playheadTick: Int? {
        guard let tick = core?.playheadTick.load(ordering: .relaxed), tick != Int.min else { return nil }
        return tick
    }

    public var playheadLoop: Int {
        core?.playheadLoop.load(ordering: .relaxed) ?? 0
    }

    public func stopAll() {
        send(EngineCommand(kind: .stopAll))
    }

    private func send(_ command: EngineCommand) {
        if let core {
            core.queue.push(command)
        } else {
            pending.append(command)
        }
    }
}

public enum EngineError: Error {
    case unsupportedFormat
    case noInput
}

/// Sequencer events in memory that never moves while the render thread may read it.
final class EventTable: @unchecked Sendable {
    let count: Int
    let events: UnsafeMutablePointer<SequenceEvent>

    init(_ source: [ScheduledEvent]) {
        count = source.count
        events = .allocate(capacity: max(1, source.count))
        events.initialize(repeating: SequenceEvent(tick: 0, slot: 0, velocity: 0, firstLoop: 0), count: max(1, source.count))
        for (index, event) in source.enumerated() {
            events[index] = SequenceEvent(
                tick: Int32(event.tick),
                slot: Int32(event.slot),
                velocity: event.velocity,
                firstLoop: Int32(event.firstLoop),
                chance: event.followsPrevious ? -1 : event.chance,
                pitch: event.pitch
            )
        }
    }

    deinit {
        events.deallocate()
    }
}
