import AVFoundation
import Model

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

    public init() {}

    public static func slot(group: GroupID, pad: Int) -> Int {
        (GroupID.allCases.firstIndex(of: group) ?? 0) * PadGroup.padCount + pad
    }

    /// The sample rate samples should be rendered at; valid after `start()`.
    public var sampleRate: Double {
        engine.outputNode.outputFormat(forBus: 0).sampleRate
    }

    public func start() throws {
        guard !isRunning else { return }
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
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
        pending.forEach { core.queue.push($0) }
        pending.removeAll()
    }

    public func load(_ buffer: SampleBuffer, slot: Int) {
        loaded.append(buffer)
        let rate = sampleRate > 0 ? buffer.sampleRate / sampleRate : 1
        send(EngineCommand(kind: .loadSlot, slot: Int32(slot), samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount, rate: rate))
    }

    public func trigger(slot: Int, velocity: Float = 1) {
        send(EngineCommand(kind: .trigger, slot: Int32(slot), value: velocity))
    }

    public func setMasterLevel(_ level: Double) {
        send(EngineCommand(kind: .masterLevel, value: Float(level)))
    }

    public func setTone(_ tone: Double) {
        send(EngineCommand(kind: .tone, value: Float(tone)))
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
}
