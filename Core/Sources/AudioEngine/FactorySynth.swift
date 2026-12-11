import Foundation
import Model

/// Synthesizes the factory kit from scratch, so the app ships no recordings.
public enum FactorySynth {
    public static func render(_ voice: FactoryKit.Voice, sampleRate: Double) -> [Float] {
        var noise = Noise(seed: UInt64(voice.rawValue.utf8.reduce(7) { $0 &* 31 &+ UInt64($1) }))
        let frames = Int(duration(of: voice) * sampleRate)
        var phase = 0.0
        var filtered: Float = 0
        return (0..<frames).map { frame in
            let t = Double(frame) / sampleRate
            let sample: Double
            switch voice {
            case .kick:
                phase += (45 + 180 * exp(-t * 28)) / sampleRate
                sample = sin(2 * .pi * phase) * exp(-t * 7)
            case .snare:
                phase += (180 + 60 * exp(-t * 30)) / sampleRate
                sample = sin(2 * .pi * phase) * exp(-t * 18) * 0.6 + noise.next() * exp(-t * 14) * 0.7
            case .clap:
                // Three quick bursts, then a tail.
                let burst = [0.0, 0.012, 0.024].reduce(0.0) { $0 + (t >= $1 ? exp(-(t - $1) * 220) : 0) }
                sample = noise.next() * (burst * 0.6 + exp(-t * 16) * 0.5)
            case .hat:
                sample = highPassed(noise.next(), state: &filtered) * exp(-t * 70)
            case .openHat:
                sample = highPassed(noise.next(), state: &filtered) * exp(-t * 9)
            case .tom:
                phase += (110 + 70 * exp(-t * 14)) / sampleRate
                sample = sin(2 * .pi * phase) * exp(-t * 6)
            case .rim:
                sample = (sin(2 * .pi * 1700 * t) + sin(2 * .pi * 440 * t) * 0.5) * exp(-t * 90) * 0.7
            case .cowbell:
                sample = (square(540 * t) + square(800 * t)) * 0.3 * exp(-t * 9)
            case .bass:
                phase += 55 / sampleRate
                sample = (sin(2 * .pi * phase) + sin(4 * .pi * phase) * 0.4 * exp(-t * 6)) * exp(-t * 3) * 0.9
            case .stab:
                // A minor triad of saws.
                let chord = [220.0, 261.63, 329.63].reduce(0.0) { $0 + saw($1 * t) }
                sample = chord * 0.22 * exp(-t * 5)
            case .blip:
                sample = sin(2 * .pi * 880 * t) * exp(-t * 30) * 0.8
            case .noise:
                filtered += Float(0.02 + 0.5 * exp(-t * 3)) * (Float(noise.next()) - filtered)
                sample = Double(filtered) * exp(-t * 2.5) * 1.4
            }
            // Fade the last few milliseconds so no sound ends on a click.
            let remaining = Double(frames - frame) / sampleRate
            return Float(sample * min(1, remaining / 0.004))
        }
    }

    static func duration(of voice: FactoryKit.Voice) -> Double {
        switch voice {
        case .hat, .rim, .blip: 0.15
        case .clap, .snare: 0.4
        case .kick, .tom, .cowbell, .openHat: 0.6
        case .bass, .stab: 1.0
        case .noise: 1.5
        }
    }

    private static func square(_ cycles: Double) -> Double {
        cycles.truncatingRemainder(dividingBy: 1) < 0.5 ? 1 : -1
    }

    private static func saw(_ cycles: Double) -> Double {
        2 * cycles.truncatingRemainder(dividingBy: 1) - 1
    }

    private static func highPassed(_ input: Double, state: inout Float) -> Double {
        state += 0.6 * (Float(input) - state)
        return input - Double(state)
    }

    /// Small deterministic generator so every launch renders identical sounds.
    private struct Noise {
        var state: UInt64

        init(seed: UInt64) {
            state = seed | 1
        }

        mutating func next() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 11) / Double(1 << 53) * 2 - 1
        }
    }
}
