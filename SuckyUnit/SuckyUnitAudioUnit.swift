import AudioEngine
import AudioToolbox
import AVFoundation
import Synchronization

/// What the render block reads. Set up before rendering starts, torn down after it stops.
private final class RenderState: @unchecked Sendable {
    var kernel: InstrumentKernel?
    var left: UnsafeMutablePointer<Float>?
    var right: UnsafeMutablePointer<Float>?
    var capacity = 0
    /// The level the host asked for, kept while no kernel exists yet.
    let level = Atomic<UInt32>(Float(0.8).bitPattern)

    func release() {
        kernel = nil
        left?.deallocate()
        right?.deallocate()
        left = nil
        right = nil
        capacity = 0
    }

    deinit {
        left?.deallocate()
        right?.deallocate()
    }
}

/// Sucky as an instrument inside other music apps: the pads of the project last open in the
/// app on notes 36 to 83, or the factory kit on 36 to 47 when the app has not been used yet.
/// It has no window of its own; the host shows its one control, the level.
public final class SuckyUnitAudioUnit: AUAudioUnit, @unchecked Sendable {
    private static let levelAddress: AUParameterAddress = 0

    private let state = RenderState()
    private let outputBus: AUAudioUnitBus
    private lazy var outputBusArray = AUAudioUnitBusArray(audioUnit: self, busType: .output, busses: [outputBus])

    public override init(componentDescription: AudioComponentDescription, options: AudioComponentInstantiationOptions = []) throws {
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2) else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        outputBus = try AUAudioUnitBus(format: format)
        outputBus.maximumChannelCount = 2
        try super.init(componentDescription: componentDescription, options: options)
        parameterTree = makeParameterTree()
    }

    public override var outputBusses: AUAudioUnitBusArray { outputBusArray }

    /// Stereo out, no audio in.
    public override var channelCapabilities: [NSNumber]? { [0, 2] }

    private func makeParameterTree() -> AUParameterTree {
        let level = AUParameterTree.createParameter(
            withIdentifier: "level",
            name: String(localized: "Level"),
            address: Self.levelAddress,
            min: 0,
            max: 1,
            unit: .linearGain,
            unitName: nil,
            flags: [.flag_IsReadable, .flag_IsWritable],
            valueStrings: nil,
            dependentParameters: nil
        )
        level.value = 0.8
        let tree = AUParameterTree.createTree(withChildren: [level])
        tree.implementorValueObserver = { [state] _, value in
            state.level.store(value.bitPattern, ordering: .relaxed)
            state.kernel?.setLevel(value)
        }
        tree.implementorValueProvider = { [state] _ in
            Float(bitPattern: state.level.load(ordering: .relaxed))
        }
        return tree
    }

    public override func allocateRenderResources() throws {
        // The render code writes exactly two channels.
        guard outputBus.format.channelCount == 2 else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(kAudioUnitErr_FormatNotSupported))
        }
        try super.allocateRenderResources()
        let sampleRate = outputBus.format.sampleRate
        // The project last open in the app, or the factory kit when there is none.
        let kernel = SharedKit.sounds(sampleRate: sampleRate).map { InstrumentKernel(sampleRate: sampleRate, sounds: $0) }
            ?? InstrumentKernel(sampleRate: sampleRate)
        kernel.setLevel(Float(bitPattern: state.level.load(ordering: .relaxed)))
        let capacity = Int(maximumFramesToRender)
        state.left = .allocate(capacity: capacity)
        state.right = .allocate(capacity: capacity)
        state.left?.initialize(repeating: 0, count: capacity)
        state.right?.initialize(repeating: 0, count: capacity)
        state.capacity = capacity
        state.kernel = kernel
    }

    public override func deallocateRenderResources() {
        super.deallocateRenderResources()
        state.release()
    }

    /// Runs on the host's audio thread: no allocation, no locks, no waiting.
    public override var internalRenderBlock: AUInternalRenderBlock {
        { [state] _, timestamp, frameCount, _, outputData, firstEvent, _ in
            let frames = Int(frameCount)
            guard let kernel = state.kernel, let left = state.left, let right = state.right else {
                return kAudioUnitErr_Uninitialized
            }
            guard frames <= state.capacity else { return kAudioUnitErr_TooManyFramesToProcess }
            let blockStart = AUEventSampleTime(timestamp.pointee.mSampleTime)
            var rendered = 0
            var event = firstEvent
            while let current = event {
                let head = current.pointee.head
                // Render up to the event so the note starts on its exact frame.
                // "Immediate" events carry a huge negative time and land at the current position.
                let offset = min(frames, max(rendered, Int(clamping: head.eventSampleTime - blockStart)))
                if offset > rendered {
                    kernel.render(frameCount: offset - rendered, left: left + rendered, right: right + rendered)
                    rendered = offset
                }
                if head.eventType == .MIDI {
                    let midi = current.pointee.MIDI
                    if midi.length >= 2 {
                        let third = midi.length >= 3 ? UInt32(midi.data.2) : 0
                        let word = 0x2000_0000 | UInt32(midi.data.0) << 16 | UInt32(midi.data.1) << 8 | third
                        if let message = MidiMessage.parse(word: word) {
                            kernel.handle(message)
                        }
                    }
                }
                if let next = head.next {
                    event = UnsafePointer(next)
                } else {
                    event = nil
                }
            }
            if frames > rendered {
                kernel.render(frameCount: frames - rendered, left: left + rendered, right: right + rendered)
            }
            // A host may bring its own buffers or ask the instrument to lend its own.
            let buffers = UnsafeMutableAudioBufferListPointer(outputData)
            let byteCount = frames * MemoryLayout<Float>.size
            if buffers.count > 0 {
                if let target = buffers[0].mData {
                    target.copyMemory(from: left, byteCount: byteCount)
                } else {
                    buffers[0].mData = UnsafeMutableRawPointer(left)
                }
            }
            if buffers.count > 1 {
                if let target = buffers[1].mData {
                    target.copyMemory(from: right, byteCount: byteCount)
                } else {
                    buffers[1].mData = UnsafeMutableRawPointer(right)
                }
            }
            return noErr
        }
    }
}
