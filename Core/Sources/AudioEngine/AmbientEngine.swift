import Foundation

/// A long, dark reverb for one channel: parallel combs into series allpasses.
struct CombReverb {
    private let lines: UnsafeMutablePointer<DelayLine>
    private let lengths: UnsafeMutablePointer<Int>
    private let tones: UnsafeMutablePointer<Float>
    private let combCount: Int
    private let lineCount: Int
    private let feedback: Float

    /// - Parameter lengths: Comb lengths followed by two allpass lengths, in frames at 44.1 kHz.
    init(sampleRate: Double, lengths source: [Int], feedback: Float) {
        lineCount = source.count
        combCount = max(0, source.count - 2)
        self.feedback = feedback
        lines = .allocate(capacity: lineCount)
        lengths = .allocate(capacity: lineCount)
        tones = .allocate(capacity: max(1, combCount))
        tones.initialize(repeating: 0, count: max(1, combCount))
        for (index, length) in source.enumerated() {
            let scaled = max(8, Int(Double(length) * sampleRate / 44_100))
            (lines + index).initialize(to: DelayLine(capacity: scaled + 2))
            (lengths + index).initialize(to: scaled)
        }
    }

    func free() {
        for index in 0..<lineCount { lines[index].free() }
        lines.deallocate()
        lengths.deallocate()
        tones.deallocate()
    }

    func process(_ input: Float) -> Float {
        var output: Float = 0
        for index in 0..<combCount {
            let delayed = lines[index].read(delay: lengths[index] - 1)
            tones[index] = delayed * 0.7 + tones[index] * 0.3
            lines[index].write(input + tones[index] * feedback)
            output += delayed
        }
        for index in combCount..<lineCount {
            let delayed = lines[index].read(delay: lengths[index] - 1)
            lines[index].write(output + delayed * 0.5)
            output = delayed - output
        }
        return output / Float(max(1, combCount))
    }
}

/// The Dark Ambient sound source: up to four samples frozen into slowly moving clouds of grains.
///
/// Runs on the render thread. All memory is allocated up front.
struct AmbientEngine {
    static let layerCount = 4
    static let grainCount = 96
    static let maximumRatios = 8

    struct Layer {
        var samples: UnsafePointer<Float>?
        var frameCount = 0
        /// Sample rate of the source over the output rate.
        var rate = 1.0
        var pitch = 1.0
        var gain: Float = 0
        var targetGain: Float = 0
        var framesUntilNextGrain = 0
        /// Where in the sample grains are taken from, 0 to 1. It wanders with drift.
        var position: Float = 0.35
        var pan: Float = 0
        var brightness: Float = 0.6
        var filterCoefficient: Float = 0.3
        var filterLeft: Float = 0
        var filterRight: Float = 0
    }

    struct Grain {
        var isActive = false
        var layer = 0
        var samples: UnsafePointer<Float>?
        var position = 0.0
        var rate = 1.0
        var age = 0
        var length = 1
        var left: Float = 0
        var right: Float = 0
        /// Share of the grain that feeds the reverb; shimmer grains live mostly there.
        var reverbSend: Float = 0.3
    }

    private let layers: UnsafeMutablePointer<Layer>
    private let grains: UnsafeMutablePointer<Grain>
    private let ratios: UnsafeMutablePointer<Double>
    private var ratioCount = 1
    private let sampleRate: Float
    private var random: UInt64 = 0x9E37_79B9_7F4A_7C15
    private var reverbLeft: CombReverb
    private var reverbRight: CombReverb
    private var tapeLeft: DelayLine
    private var tapeRight: DelayLine
    private var wowPhase: Float = 0
    private var flutterPhase: Float = 0
    private var master: Float = 0
    private var masterTarget: Float = 0
    private var masterStep: Float = 0

    var grainSeconds: Float = 0.4
    var density: Float = 8
    var spray: Float = 0.3
    var reverseProbability: Float = 0.2
    var drift: Float = 0.5
    var shimmer: Float = 0.3
    var sub: Float = 0.3
    var space: Float = 0.6

    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        layers = .allocate(capacity: Self.layerCount)
        layers.initialize(repeating: Layer(), count: Self.layerCount)
        grains = .allocate(capacity: Self.grainCount)
        grains.initialize(repeating: Grain(), count: Self.grainCount)
        ratios = .allocate(capacity: Self.maximumRatios)
        ratios.initialize(repeating: 1, count: Self.maximumRatios)
        // Different lengths left and right keep the tail wide.
        reverbLeft = CombReverb(sampleRate: sampleRate, lengths: [1557, 1617, 1491, 1422, 1277, 1356, 225, 556], feedback: 0.93)
        reverbRight = CombReverb(sampleRate: sampleRate, lengths: [1580, 1640, 1514, 1445, 1300, 1379, 248, 579], feedback: 0.93)
        tapeLeft = DelayLine(capacity: Int(sampleRate * 0.05))
        tapeRight = DelayLine(capacity: Int(sampleRate * 0.05))
    }

    func free() {
        layers.deallocate()
        grains.deallocate()
        ratios.deallocate()
        reverbLeft.free()
        reverbRight.free()
        tapeLeft.free()
        tapeRight.free()
    }

    var isAudible: Bool { master > 0 || masterTarget > 0 }

    mutating func setLayer(_ index: Int, samples: UnsafePointer<Float>?, frameCount: Int, rate: Double, pitch: Double, gain: Float) {
        guard index >= 0, index < Self.layerCount else { return }
        // Grains already sounding keep their old sample, so a change crossfades by itself.
        layers[index].samples = frameCount > 8 ? samples : nil
        layers[index].frameCount = frameCount
        layers[index].rate = rate
        layers[index].pitch = pitch
        layers[index].targetGain = gain
    }

    mutating func setRatio(_ index: Int, ratio: Double, count: Int) {
        guard index >= 0, index < Self.maximumRatios else { return }
        ratios[index] = ratio
        ratioCount = min(Self.maximumRatios, max(1, count))
    }

    /// Fades the whole mode to `gain` over `seconds`.
    mutating func setMaster(_ gain: Float, seconds: Float) {
        masterTarget = min(1, max(0, gain))
        masterStep = abs(masterTarget - master) / max(1, seconds * sampleRate)
    }

    /// Stops every grain at once, for when a sample is about to be replaced.
    mutating func silence() {
        for index in 0..<Self.grainCount { grains[index].isActive = false }
    }

    /// Adds the ambient mix to the two channels.
    mutating func render(frameCount: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) {
        // Layers settle to their gain over a few seconds: the long crossfade.
        let gainEase = 1 / (2 * sampleRate)
        for frame in 0..<frameCount {
            if master < masterTarget {
                master = min(masterTarget, master + masterStep)
            } else if master > masterTarget {
                master = max(masterTarget, master - masterStep)
            }
            for index in 0..<Self.layerCount {
                layers[index].gain += (layers[index].targetGain - layers[index].gain) * gainEase
                guard layers[index].samples != nil, layers[index].targetGain > 0 else { continue }
                layers[index].framesUntilNextGrain -= 1
                if layers[index].framesUntilNextGrain <= 0 {
                    spawnGrain(layer: index)
                }
            }
            var dryLeft: Float = 0
            var dryRight: Float = 0
            var reverbInput: Float = 0
            for index in 0..<Self.grainCount where grains[index].isActive {
                guard let samples = grains[index].samples else {
                    grains[index].isActive = false
                    continue
                }
                let whole = Int(grains[index].position)
                let fraction = Float(grains[index].position - Double(whole))
                let sample = samples[whole] + (samples[whole + 1] - samples[whole]) * fraction
                let phase = Float(grains[index].age) / Float(grains[index].length)
                // A parabolic window: silent at both ends, so grains never click.
                let shaped = sample * 4 * phase * (1 - phase) * layers[grains[index].layer].gain
                let layer = grains[index].layer
                layers[layer].filterLeft += layers[layer].filterCoefficient * (shaped * grains[index].left - layers[layer].filterLeft)
                layers[layer].filterRight += layers[layer].filterCoefficient * (shaped * grains[index].right - layers[layer].filterRight)
                reverbInput += shaped * grains[index].reverbSend
                grains[index].position += grains[index].rate
                grains[index].age += 1
                if grains[index].age >= grains[index].length {
                    grains[index].isActive = false
                }
            }
            for index in 0..<Self.layerCount {
                dryLeft += layers[index].filterLeft
                dryRight += layers[index].filterRight
                // Without a grain feeding them, the filters ring down instead of holding a value.
                layers[index].filterLeft *= 0.999
                layers[index].filterRight *= 0.999
            }
            // Tape: a short delay whose length wobbles slowly (wow) and quickly (flutter).
            wowPhase += 2 * .pi * 0.35 / sampleRate
            flutterPhase += 2 * .pi * 6.3 / sampleRate
            if wowPhase > 2 * .pi { wowPhase -= 2 * .pi }
            if flutterPhase > 2 * .pi { flutterPhase -= 2 * .pi }
            let wobble = (0.004 + drift * (0.0015 * sinf(wowPhase) + 0.00012 * sinf(flutterPhase))) * sampleRate
            tapeLeft.write(dryLeft)
            tapeRight.write(dryRight)
            let tapedLeft = tanhf(tapeLeft.read(fractionalDelay: wobble) * 1.6) * 0.75
            let tapedRight = tanhf(tapeRight.read(fractionalDelay: wobble * 1.07) * 1.6) * 0.75
            let wetLeft = reverbLeft.process(reverbInput + tapedLeft * 0.4)
            let wetRight = reverbRight.process(reverbInput + tapedRight * 0.4)
            left[frame] += tanhf((tapedLeft + wetLeft * space * 1.4) * master)
            right[frame] += tanhf((tapedRight + wetRight * space * 1.4) * master)
        }
    }

    private mutating func nextRandom() -> Float {
        random ^= random << 13
        random ^= random >> 7
        random ^= random << 17
        return Float(random >> 40) / Float(1 << 24)
    }

    private mutating func spawnGrain(layer index: Int) {
        let frameCount = layers[index].frameCount
        // Never more grains at once than the pool can give this layer.
        let perLayer = Float(Self.grainCount / Self.layerCount)
        let rate = min(max(0.5, density), perLayer / max(0.02, grainSeconds))
        layers[index].framesUntilNextGrain = max(16, Int(sampleRate / rate * (0.5 + nextRandom())))
        guard let samples = layers[index].samples, frameCount > 8 else { return }

        // Generative motion: each grain nudges the layer's position, pan and brightness.
        layers[index].position = min(0.95, max(0.02, layers[index].position + (nextRandom() - 0.5) * 0.06 * drift))
        layers[index].pan = min(1, max(-1, layers[index].pan + (nextRandom() - 0.5) * 0.3 * drift))
        layers[index].brightness = min(1, max(0.15, layers[index].brightness + (nextRandom() - 0.5) * 0.1 * drift))
        let cutoff = 250 * powf(40, layers[index].brightness)
        layers[index].filterCoefficient = min(1, 1 - expf(-2 * .pi * cutoff / sampleRate))

        var slot = -1
        for candidate in 0..<Self.grainCount where !grains[candidate].isActive {
            slot = candidate
            break
        }
        guard slot >= 0 else { return }

        var pitch = layers[index].pitch
        var reverbSend: Float = 0.35
        var level: Float = 1
        let choice = nextRandom()
        if choice < sub * 0.3 {
            pitch *= 0.5
        } else if choice < sub * 0.3 + shimmer * 0.3 {
            // Shimmer: an octave up, heard mostly through the reverb.
            pitch *= 2
            reverbSend = 1
            level = 0.35
        } else if ratioCount > 1, nextRandom() < 0.35 * drift {
            // Scale lock: a grain may only jump to a note of the chosen scale.
            pitch *= ratios[min(ratioCount - 1, Int(nextRandom() * Float(ratioCount)))]
        }
        pitch *= Double(1 + (nextRandom() - 0.5) * 0.008 * drift)
        var step = layers[index].rate * pitch
        var length = max(64, Int(grainSeconds * sampleRate))
        let room = Double(frameCount - 3)
        if Double(length) * step > room {
            length = max(16, Int(room / step))
        }
        let span = Double(length) * step
        let center = Double(layers[index].position + (nextRandom() - 0.5) * spray) * Double(frameCount)
        var start = min(max(1, center - span / 2), max(1, room - span))
        if nextRandom() < reverseProbability {
            start += span
            step = -step
        }
        let overlap = max(1, rate * grainSeconds)
        let amplitude = level * 0.9 / sqrtf(overlap)
        let pan = layers[index].pan * 0.8
        grains[slot] = Grain(
            isActive: true,
            layer: index,
            samples: samples,
            position: min(max(1, start), room),
            rate: step,
            age: 0,
            length: length,
            left: amplitude * sqrtf((1 - pan) / 2),
            right: amplitude * sqrtf((1 + pan) / 2),
            reverbSend: reverbSend
        )
    }
}
