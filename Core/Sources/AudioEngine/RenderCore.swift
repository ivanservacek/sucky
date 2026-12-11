import AVFAudio
import Foundation
import Synchronization

/// The real-time heart of the engine: a fixed pool of sample voices mixed to stereo.
///
/// `process` runs on the render thread. It never allocates, locks or calls into the runtime;
/// everything it touches is preallocated here and changed only through the command queue.
final class RenderCore: @unchecked Sendable {
    struct Voice {
        var isActive = false
        var slot: Int32 = 0
        var position: Double = 0
        var rate: Double = 1
        var gain: Float = 0
        /// Multiplier that ramps to zero when the voice is released or stolen.
        var fade: Float = 1
        var isReleasing = false
        var age: UInt64 = 0
        /// Frames to wait inside the current block before sounding, for sample-accurate starts.
        var delay: Int32 = 0
    }

    struct Slot {
        var samples: UnsafePointer<Float>?
        var frameCount = 0
        /// Ratio between the sample's own rate and the output rate.
        var rate: Double = 1
        /// First frame played and the frame after the last one played.
        var start = 0
        var end = 0
        var pitch: Double = 1
        /// 0 one-shot, 1 gate, 2 loop.
        var mode: UInt8 = 0
        /// Zero means the slot chokes nothing.
        var choke: Int32 = 0
    }

    private static let tolerance = 1e-6

    let voiceCount: Int
    let slotCount: Int
    let queue: CommandQueue
    private let voices: UnsafeMutablePointer<Voice>
    private let slots: UnsafeMutablePointer<Slot>
    private let sampleRate: Double
    private let fadeStep: Float
    private var clock: UInt64 = 0
    private var masterLevel: Float = 0.8
    private var filterCoefficient: Float = 1
    private var filterState: Float = 0

    // Sequencer state, touched only by the render thread.
    private var events: UnsafePointer<SequenceEvent>?
    private var eventCount = 0
    private var cursor = 0
    private var lengthInTicks = 384
    private var isPlaying = false
    /// Position in ticks. Negative while counting in.
    private var position = 0.0
    private var ticksPerFrame = 0.0
    private var loopCount: Int32 = 0
    private var metronomeOn = false
    private var lastBeat = Int.min
    private var clickFramesLeft = 0
    private var clickPhase: Float = 0
    private var clickStep: Float = 0
    /// What the UI reads to draw the playhead and time live recording. `Int.min` means stopped.
    let playheadTick = Atomic<Int>(Int.min)
    let playheadLoop = Atomic<Int>(0)

    init(configuration: EngineConfiguration, slotCount: Int) {
        voiceCount = configuration.maxVoices
        self.slotCount = slotCount
        sampleRate = configuration.sampleRate
        // Five milliseconds is short enough to feel instant and long enough not to click.
        fadeStep = Float(1 / (0.005 * configuration.sampleRate))
        queue = CommandQueue(capacity: 1024)
        ticksPerFrame = 120 * 96 / 60 / configuration.sampleRate
        voices = .allocate(capacity: voiceCount)
        voices.initialize(repeating: Voice(), count: voiceCount)
        slots = .allocate(capacity: slotCount)
        slots.initialize(repeating: Slot(), count: slotCount)
    }

    deinit {
        voices.deallocate()
        slots.deallocate()
    }

    var activeVoiceCount: Int {
        (0..<voiceCount).reduce(0) { $0 + (voices[$1].isActive ? 1 : 0) }
    }

    /// Renders `frameCount` frames. The two channels receive the same mono mix for now.
    func process(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        while let command = queue.pop() {
            apply(command)
        }
        for frame in 0..<frameCount {
            left[frame] = 0
        }
        if isPlaying {
            advanceSequencer(frameCount: frameCount, output: left)
        }
        for index in 0..<voiceCount where voices[index].isActive {
            mix(voice: &voices[index], frameCount: frameCount, into: left)
        }
        for frame in 0..<frameCount {
            filterState += filterCoefficient * (left[frame] * masterLevel - filterState)
            // Soft clip so stacked voices saturate instead of wrapping.
            let output = tanhf(filterState)
            left[frame] = output
            right[frame] = output
        }
    }

    private func mix(voice: inout Voice, frameCount: Int, into output: UnsafeMutablePointer<Float>) {
        let slot = slots[Int(voice.slot)]
        guard let samples = slot.samples, slot.end - slot.start > 1 else {
            voice.isActive = false
            return
        }
        let firstFrame = Double(slot.start)
        let lastFrame = Double(slot.end - 1)
        let firstOutputFrame = min(frameCount, Int(voice.delay))
        voice.delay = 0
        for frame in firstOutputFrame..<frameCount {
            if voice.position >= lastFrame {
                guard slot.mode == 2 else {
                    voice.isActive = false
                    return
                }
                voice.position = firstFrame
            }
            let index = Int(voice.position)
            let fraction = Float(voice.position - Double(index))
            let sample = samples[index] + (samples[index + 1] - samples[index]) * fraction
            output[frame] += sample * voice.gain * voice.fade
            voice.position += voice.rate
            if voice.isReleasing {
                voice.fade -= fadeStep
                if voice.fade <= 0 {
                    voice.isActive = false
                    return
                }
            }
        }
    }

    private func apply(_ command: EngineCommand) {
        let slotIndex = Int(command.slot)
        switch command.kind {
        case .trigger:
            guard slotIndex >= 0, slotIndex < slotCount, slots[slotIndex].samples != nil else { return }
            startVoice(slot: command.slot, velocity: command.value, delay: 0)
        case .release:
            // One-shots ignore the finger lifting.
            guard slotIndex >= 0, slotIndex < slotCount, slots[slotIndex].mode != 0 else { return }
            fadeOut(slot: command.slot)
        case .loadSlot:
            guard slotIndex >= 0, slotIndex < slotCount else { return }
            for index in 0..<voiceCount where voices[index].slot == command.slot {
                voices[index].isActive = false
            }
            slots[slotIndex] = Slot(samples: command.samples, frameCount: command.frameCount, rate: command.rate, start: 0, end: command.frameCount)
        case .configureSlot:
            guard slotIndex >= 0, slotIndex < slotCount else { return }
            let frameCount = slots[slotIndex].frameCount
            let start = min(max(0, command.start), max(0, frameCount - 2))
            slots[slotIndex].start = start
            slots[slotIndex].end = min(frameCount, max(start + 2, command.frameCount))
            slots[slotIndex].pitch = command.rate
            slots[slotIndex].mode = command.mode
            slots[slotIndex].choke = command.choke
        case .masterLevel:
            masterLevel = command.value
        case .tone:
            // Map 0...1 to a cutoff from 200 Hz to 20 kHz on a musical (exponential) scale.
            let cutoff = 200 * powf(100, min(1, max(0, command.value)))
            filterCoefficient = min(1, 1 - expf(-2 * .pi * cutoff / Float(sampleRate)))
        case .setPattern:
            events = command.events
            eventCount = command.frameCount
            lengthInTicks = max(1, command.start)
            // Resume after the playhead so nothing already played fires twice.
            cursor = 0
            if let events = command.events {
                while cursor < eventCount, Double(events[cursor].tick) <= position { cursor += 1 }
            }
        case .play:
            position = Double(command.start)
            cursor = 0
            loopCount = 0
            lastBeat = Int.min
            isPlaying = true
        case .stop:
            isPlaying = false
            clickFramesLeft = 0
            playheadTick.store(Int.min, ordering: .relaxed)
        case .tempo:
            // 96 ticks per beat.
            ticksPerFrame = command.rate * 96 / 60 / sampleRate
        case .metronome:
            metronomeOn = command.mode != 0
        case .stopAll:
            for index in 0..<voiceCount {
                voices[index].isReleasing = true
            }
        }
    }

    private func startVoice(slot: Int32, velocity: Float, delay: Int32) {
        let slotIndex = Int(slot)
        guard slotIndex >= 0, slotIndex < slotCount, slots[slotIndex].samples != nil else { return }
        fadeOut(slot: slot)
        let choke = slots[slotIndex].choke
        if choke > 0 {
            for index in 0..<voiceCount where voices[index].isActive && slots[Int(voices[index].slot)].choke == choke {
                voices[index].isReleasing = true
            }
        }
        let index = freeVoiceIndex()
        clock &+= 1
        voices[index] = Voice(
            isActive: true,
            slot: slot,
            position: Double(slots[slotIndex].start),
            rate: slots[slotIndex].rate * slots[slotIndex].pitch,
            gain: velocity,
            age: clock,
            delay: delay
        )
    }

    /// Walks the playhead through the block, starting voices and metronome clicks on exact frames.
    private func advanceSequencer(frameCount: Int, output: UnsafeMutablePointer<Float>) {
        for frame in 0..<frameCount {
            // The tolerance absorbs rounding from adding a fractional tick every frame.
            if position >= Double(lengthInTicks) - Self.tolerance {
                position = max(0, position - Double(lengthInTicks))
                cursor = 0
                loopCount &+= 1
            }
            let beat = Int(((position + Self.tolerance) / 96).rounded(.down))
            if beat != lastBeat {
                lastBeat = beat
                if metronomeOn || position < 0 {
                    // The first beat of a bar clicks higher.
                    let isDownbeat = ((beat % 4) + 4) % 4 == 0
                    clickStep = 2 * .pi * (isDownbeat ? 1760 : 1175) / Float(sampleRate)
                    clickPhase = 0
                    clickFramesLeft = Int(sampleRate * 0.03)
                }
            }
            while cursor < eventCount, let events, Double(events[cursor].tick) <= position + Self.tolerance {
                let event = events[cursor]
                cursor += 1
                if loopCount >= event.firstLoop {
                    startVoice(slot: event.slot, velocity: event.velocity, delay: Int32(frame))
                }
            }
            if clickFramesLeft > 0 {
                let envelope = Float(clickFramesLeft) / Float(sampleRate * 0.03)
                output[frame] += sinf(clickPhase) * envelope * 0.35
                clickPhase += clickStep
                clickFramesLeft -= 1
            }
            position += ticksPerFrame
        }
        playheadTick.store(Int(position.rounded(.down)), ordering: .relaxed)
        playheadLoop.store(Int(loopCount), ordering: .relaxed)
    }

    private func fadeOut(slot: Int32) {
        for index in 0..<voiceCount where voices[index].isActive && voices[index].slot == slot {
            voices[index].isReleasing = true
        }
    }

    /// A free voice, or the oldest one when the pool is exhausted.
    private func freeVoiceIndex() -> Int {
        var oldest = 0
        for index in 0..<voiceCount {
            if !voices[index].isActive { return index }
            if voices[index].age < voices[oldest].age { oldest = index }
        }
        return oldest
    }
}

extension RenderCore {
    /// The block the audio unit calls on the render thread.
    ///
    /// Built here, outside any actor, so the closure carries no isolation and the runtime
    /// never checks for the main actor on the audio thread.
    func makeRenderBlock() -> AVAudioSourceNodeRenderBlock {
        { [self] _, _, frameCount, audioBufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard buffers.count >= 2,
                  let left = buffers[0].mData?.assumingMemoryBound(to: Float.self),
                  let right = buffers[1].mData?.assumingMemoryBound(to: Float.self)
            else { return noErr }
            process(frameCount: Int(frameCount), left: left, right: right)
            return noErr
        }
    }
}
