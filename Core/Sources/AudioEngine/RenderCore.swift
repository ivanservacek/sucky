import AVFAudio
import Foundation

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
    }

    struct Slot {
        var samples: UnsafePointer<Float>?
        var frameCount = 0
        var rate: Double = 1
    }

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

    init(configuration: EngineConfiguration, slotCount: Int) {
        voiceCount = configuration.maxVoices
        self.slotCount = slotCount
        sampleRate = configuration.sampleRate
        // Five milliseconds is short enough to feel instant and long enough not to click.
        fadeStep = Float(1 / (0.005 * configuration.sampleRate))
        queue = CommandQueue(capacity: 1024)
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
        guard let samples = slot.samples else {
            voice.isActive = false
            return
        }
        let lastFrame = Double(slot.frameCount - 1)
        for frame in 0..<frameCount {
            guard voice.position < lastFrame else {
                voice.isActive = false
                return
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
            release(slot: command.slot)
            let index = freeVoiceIndex()
            clock &+= 1
            voices[index] = Voice(
                isActive: true,
                slot: command.slot,
                position: 0,
                rate: slots[slotIndex].rate,
                gain: command.value,
                age: clock
            )
        case .release:
            release(slot: command.slot)
        case .loadSlot:
            guard slotIndex >= 0, slotIndex < slotCount else { return }
            for index in 0..<voiceCount where voices[index].slot == command.slot {
                voices[index].isActive = false
            }
            slots[slotIndex] = Slot(samples: command.samples, frameCount: command.frameCount, rate: command.rate)
        case .masterLevel:
            masterLevel = command.value
        case .tone:
            // Map 0...1 to a cutoff from 200 Hz to 20 kHz on a musical (exponential) scale.
            let cutoff = 200 * powf(100, min(1, max(0, command.value)))
            filterCoefficient = min(1, 1 - expf(-2 * .pi * cutoff / Float(sampleRate)))
        case .stopAll:
            for index in 0..<voiceCount {
                voices[index].isReleasing = true
            }
        }
    }

    private func release(slot: Int32) {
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
