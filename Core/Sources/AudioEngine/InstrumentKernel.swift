import Model
import Synchronization

/// The sampler as a self-contained instrument for a plug-in host:
/// the factory kit on twelve notes, MIDI in, stereo out.
///
/// After `init`, everything except `setLevel` and `level` belongs to the render thread.
public final class InstrumentKernel: @unchecked Sendable {
    /// The note that plays the first pad; the other pads follow, one note each.
    public static let firstNote = 36

    private let core: RenderCore
    /// Keeps the sample memory alive for as long as the render code may read it.
    private let buffers: [SampleBuffer]
    private let wantedLevel = Atomic<UInt32>(Float(0.8).bitPattern)
    private var appliedLevel: UInt32 = 0

    public init(sampleRate: Double) {
        var configuration = EngineConfiguration.default
        configuration.sampleRate = sampleRate
        core = RenderCore(configuration: configuration, slotCount: GroupID.allCases.count * PadGroup.padCount)
        buffers = FactoryKit.Voice.allCases.map { voice in
            SampleBuffer(samples: FactorySynth.render(voice, sampleRate: sampleRate), sampleRate: sampleRate)
        }
        // Nothing renders yet, so this thread may fill the queue the render thread owns afterwards.
        let pads = FactoryKit.project(name: "").group(.a)?.pads ?? []
        for (slot, buffer) in buffers.enumerated() {
            core.queue.push(EngineCommand(kind: .loadSlot, slot: Int32(slot), samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount, rate: 1))
            if let pad = pads.first(where: { $0.index == slot }) {
                core.queue.push(.configure(slot: slot, pad: pad, frameCount: buffer.frameCount))
            }
        }
    }

    /// Safe from any thread; the render thread picks the value up at its next block.
    public func setLevel(_ value: Float) {
        wantedLevel.store(min(1, max(0, value)).bitPattern, ordering: .relaxed)
    }

    public var level: Float {
        Float(bitPattern: wantedLevel.load(ordering: .relaxed))
    }

    /// Render thread only. Notes outside the kit and messages other than notes are ignored.
    public func handle(_ message: MidiMessage) {
        switch message {
        case .noteOn(let note, let velocity):
            let slot = note - Self.firstNote
            guard slot >= 0, slot < buffers.count else { return }
            core.queue.push(EngineCommand(kind: .trigger, slot: Int32(slot), value: Float(velocity) / 127, rate: 1))
        case .noteOff(let note):
            let slot = note - Self.firstNote
            guard slot >= 0, slot < buffers.count else { return }
            core.queue.push(EngineCommand(kind: .release, slot: Int32(slot)))
        default:
            break
        }
    }

    /// Render thread only. Messages handled before this call sound on its first frame.
    public func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        let wanted = wantedLevel.load(ordering: .relaxed)
        if wanted != appliedLevel {
            appliedLevel = wanted
            core.queue.push(EngineCommand(kind: .masterLevel, value: Float(bitPattern: wanted)))
        }
        core.process(frameCount: frameCount, left: left, right: right)
    }
}
