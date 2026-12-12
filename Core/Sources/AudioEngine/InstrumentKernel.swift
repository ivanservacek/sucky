import Model
import Synchronization

/// One pad's sound for the instrument: what plays, how, and on which slot.
/// Slots run through the groups in order, twelve pads each, so slot 0 is pad 1 of group A.
public struct InstrumentSound: Sendable {
    public var slot: Int
    public var buffer: SampleBuffer
    public var pad: Pad

    public init(slot: Int, buffer: SampleBuffer, pad: Pad) {
        self.slot = slot
        self.buffer = buffer
        self.pad = pad
    }
}

/// The sampler as a self-contained instrument for a plug-in host:
/// the pads on consecutive notes, MIDI in, stereo out.
///
/// After `init`, everything except `setLevel` and `level` belongs to the render thread.
public final class InstrumentKernel: @unchecked Sendable {
    /// The note that plays the first pad; the other pads follow, one note each.
    public static let firstNote = 36
    public static let slotCount = GroupID.allCases.count * PadGroup.padCount

    private let core: RenderCore
    /// Keeps the sample memory alive for as long as the render code may read it.
    private let buffers: [SampleBuffer]
    /// Which slots hold a sound. Fixed after `init`, so the render thread reads it freely.
    private let isLoaded: [Bool]
    private let wantedLevel = Atomic<UInt32>(Float(0.8).bitPattern)
    private var appliedLevel: UInt32 = 0

    /// The factory kit on the first twelve notes.
    public convenience init(sampleRate: Double) {
        let pads = FactoryKit.project(name: "").group(.a)?.pads ?? []
        let sounds = FactoryKit.Voice.allCases.enumerated().map { slot, voice in
            InstrumentSound(
                slot: slot,
                buffer: SampleBuffer(samples: FactorySynth.render(voice, sampleRate: sampleRate), sampleRate: sampleRate),
                pad: pads.first { $0.index == slot } ?? Pad(index: slot)
            )
        }
        self.init(sampleRate: sampleRate, sounds: sounds)
    }

    /// Any set of pads, such as the project last open in the app.
    public init(sampleRate: Double, sounds: [InstrumentSound]) {
        var configuration = EngineConfiguration.default
        configuration.sampleRate = sampleRate
        core = RenderCore(configuration: configuration, slotCount: Self.slotCount)
        let usable = sounds.filter { (0..<Self.slotCount).contains($0.slot) }
        buffers = usable.map(\.buffer)
        var loaded = [Bool](repeating: false, count: Self.slotCount)
        // Nothing renders yet, so this thread may fill the queue the render thread owns afterwards.
        for sound in usable {
            let buffer = sound.buffer
            let rate = sampleRate > 0 ? buffer.sampleRate / sampleRate : 1
            core.queue.push(EngineCommand(kind: .loadSlot, slot: Int32(sound.slot), samples: UnsafePointer(buffer.samples), frameCount: buffer.frameCount, rate: rate))
            core.queue.push(.configure(slot: sound.slot, pad: sound.pad, frameCount: buffer.frameCount))
            loaded[sound.slot] = true
        }
        isLoaded = loaded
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
            guard slot >= 0, slot < isLoaded.count, isLoaded[slot] else { return }
            core.queue.push(EngineCommand(kind: .trigger, slot: Int32(slot), value: Float(velocity) / 127, rate: 1))
        case .noteOff(let note):
            let slot = note - Self.firstNote
            guard slot >= 0, slot < isLoaded.count, isLoaded[slot] else { return }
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
