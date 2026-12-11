import Foundation

/// A circular buffer with memory that never moves, for use on the render thread.
struct DelayLine {
    let buffer: UnsafeMutablePointer<Float>
    let capacity: Int
    var writeIndex = 0

    init(capacity: Int) {
        self.capacity = max(2, capacity)
        buffer = .allocate(capacity: self.capacity)
        buffer.initialize(repeating: 0, count: self.capacity)
    }

    func free() {
        buffer.deallocate()
    }

    mutating func write(_ value: Float) {
        buffer[writeIndex] = value
        writeIndex += 1
        if writeIndex == capacity { writeIndex = 0 }
    }

    /// The value written `delay` frames before the most recent one.
    func read(delay: Int) -> Float {
        var index = writeIndex - 1 - min(max(0, delay), capacity - 1)
        if index < 0 { index += capacity }
        return buffer[index]
    }

    func read(fractionalDelay delay: Float) -> Float {
        let whole = Int(delay)
        let fraction = delay - Float(whole)
        let near = read(delay: whole)
        return near + (read(delay: whole + 1) - near) * fraction
    }
}

/// The one send effect all groups share. Every kind keeps its own preallocated memory.
struct SendEffect {
    enum Kind: UInt8 {
        case delay, reverb, drive, chorus
    }

    var kind = Kind.delay
    /// Echo spacing in frames; the core keeps it in time with the tempo.
    var delayFrames = 18_000
    private let sampleRate: Float
    private var echo: DelayLine
    private var echoTone: Float = 0
    private var chorus: DelayLine
    private var chorusPhase: Float = 0
    /// Four combs followed by two allpasses: a classic small-room reverb.
    private let reverbLines: UnsafeMutablePointer<DelayLine>
    private let reverbLengths: UnsafeMutablePointer<Int>
    private let combTone: UnsafeMutablePointer<Float>

    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        echo = DelayLine(capacity: Int(sampleRate * 2))
        chorus = DelayLine(capacity: Int(sampleRate * 0.06))
        let scale = sampleRate / 44_100
        let lengths = [1557, 1617, 1491, 1422, 225, 556].map { Int(Double($0) * scale) }
        reverbLines = .allocate(capacity: lengths.count)
        reverbLengths = .allocate(capacity: lengths.count)
        combTone = .allocate(capacity: 4)
        combTone.initialize(repeating: 0, count: 4)
        for (index, length) in lengths.enumerated() {
            (reverbLines + index).initialize(to: DelayLine(capacity: length + 2))
            (reverbLengths + index).initialize(to: length)
        }
    }

    func free() {
        echo.free()
        chorus.free()
        for index in 0..<6 { reverbLines[index].free() }
        reverbLines.deallocate()
        reverbLengths.deallocate()
        combTone.deallocate()
    }

    /// Returns only the effect's own signal for one input frame.
    mutating func process(_ input: Float) -> Float {
        switch kind {
        case .delay:
            let delayed = echo.read(delay: min(delayFrames, echo.capacity - 1) - 1)
            // Each repeat is a little darker and quieter than the last.
            echoTone += 0.4 * (delayed - echoTone)
            echo.write(input + echoTone * 0.45)
            return delayed
        case .reverb:
            var output: Float = 0
            for index in 0..<4 {
                let delayed = reverbLines[index].read(delay: reverbLengths[index] - 1)
                combTone[index] = delayed * 0.8 + combTone[index] * 0.2
                reverbLines[index].write(input + combTone[index] * 0.84)
                output += delayed
            }
            for index in 4..<6 {
                let delayed = reverbLines[index].read(delay: reverbLengths[index] - 1)
                reverbLines[index].write(output + delayed * 0.5)
                output = delayed - output
            }
            return output * 0.25
        case .drive:
            return tanhf(input * 6) * 0.6
        case .chorus:
            chorus.write(input)
            chorusPhase += 2 * .pi * 0.6 / sampleRate
            if chorusPhase > 2 * .pi * 10 { chorusPhase -= 2 * .pi * 10 }
            let first = (0.012 + 0.004 * sinf(chorusPhase)) * sampleRate
            let second = (0.018 + 0.005 * sinf(chorusPhase * 1.3 + 1)) * sampleRate
            return (chorus.read(fractionalDelay: first) + chorus.read(fractionalDelay: second)) * 0.7
        }
    }
}

/// Effects held live on the whole mix. Engaging and releasing crossfade, so neither clicks.
struct PunchEffect {
    enum Kind: UInt8 {
        case none, stutter, loopRepeat, sweep, tapeStop, dive
    }

    private(set) var kind = Kind.none
    private var isEngaged = false
    private var mix: Float = 0
    private var history: DelayLine
    private let sampleRate: Float
    private var loopLength = 1
    private var loopPosition = 0
    private var rate: Float = 1
    private var lag: Float = 0
    private var coefficient: Float = 1
    private var first: Float = 0
    private var second: Float = 0

    init(sampleRate: Double) {
        self.sampleRate = Float(sampleRate)
        history = DelayLine(capacity: Int(sampleRate * 2))
    }

    func free() {
        history.free()
    }

    /// - Parameter loopFrames: Length of the repeated slice for the two looping kinds.
    mutating func engage(_ kind: Kind, loopFrames: Int) {
        guard kind != .none else {
            isEngaged = false
            return
        }
        self.kind = kind
        isEngaged = true
        loopLength = min(max(64, loopFrames), history.capacity - 1)
        loopPosition = 0
        rate = 1
        lag = 0
        coefficient = 1
    }

    mutating func process(_ dry: Float) -> Float {
        guard kind != .none else {
            history.write(dry)
            return dry
        }
        var wet = dry
        switch kind {
        case .none:
            break
        case .stutter, .loopRepeat:
            // The history is frozen while the slice repeats.
            wet = history.read(delay: loopLength - 1 - loopPosition)
            loopPosition += 1
            if loopPosition == loopLength { loopPosition = 0 }
        case .sweep:
            history.write(dry)
            // The filter closes over about a second and a half, then stays shut.
            coefficient = max(0.02, coefficient * (1 - 3 / sampleRate))
            first += coefficient * (dry - first)
            second += coefficient * (first - second)
            wet = second
        case .tapeStop:
            history.write(dry)
            rate = max(0, rate - 1 / (0.9 * sampleRate))
            lag = min(lag + 1 - rate, Float(history.capacity - 3))
            wet = history.read(fractionalDelay: lag) * min(1, rate * 4)
        case .dive:
            history.write(dry)
            rate = max(0.5, rate - 0.5 / (1.2 * sampleRate))
            lag += 1 - rate
            if lag > Float(history.capacity - 3) { lag = 0 }
            wet = history.read(fractionalDelay: lag)
        }
        mix = min(1, max(0, mix + (isEngaged ? 1 : -1) / 256))
        if !isEngaged && mix <= 0 {
            kind = .none
        }
        return dry + (wet - dry) * mix
    }
}

/// Glues the mix together: loud peaks are turned down, the whole is made up in level.
struct Compressor {
    private var envelope: Float = 0
    private let attack: Float
    private let release: Float

    init(sampleRate: Double) {
        attack = 1 - expf(-1 / Float(0.005 * sampleRate))
        release = 1 - expf(-1 / Float(0.12 * sampleRate))
    }

    mutating func process(_ input: Float) -> Float {
        let level = abs(input)
        envelope += (level > envelope ? attack : release) * (level - envelope)
        let threshold: Float = 0.5
        var gain: Float = 1
        if envelope > threshold {
            gain = (threshold + (envelope - threshold) / 4) / envelope
        }
        return input * gain * 1.3
    }
}
