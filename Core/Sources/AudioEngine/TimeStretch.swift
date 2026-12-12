import Foundation

/// Makes a sound longer or shorter without changing its pitch.
///
/// Overlapping windows are laid down at a new spacing. Before each window is placed, the
/// source position is nudged to where the waveform lines up best with what was laid down
/// last, which keeps drums from doubling and tones from wobbling.
public enum TimeStretch {
    /// Sensible limits: beyond these the result stops sounding like the original.
    public static let ratioRange = 0.5...2.0

    /// Returns the sound with `ratio` times its length. A ratio of 2 plays for twice as long.
    public static func stretch(_ source: [Float], ratio: Double) -> [Float] {
        let ratio = min(max(ratio, ratioRange.lowerBound), ratioRange.upperBound)
        let window = 2048
        let hop = window / 2
        let tolerance = 384
        guard source.count > window * 2, abs(ratio - 1) > 0.001 else { return source }

        let outputCount = Int((Double(source.count) * ratio).rounded())
        var output = [Float](repeating: 0, count: outputCount + window)
        var weight = [Float](repeating: 0, count: outputCount + window)
        let shape = (0..<window).map { index in
            Float(0.5 - 0.5 * cos(2 * Double.pi * Double(index) / Double(window)))
        }
        let lastStart = source.count - window
        let sourceHop = Double(hop) / ratio
        // Where the previous window would continue if the sound were played straight on.
        var natural = 0
        var frame = 0
        source.withUnsafeBufferPointer { input in
            while frame * hop < outputCount {
                let ideal = min(lastStart, Int((Double(frame) * sourceHop).rounded()))
                var start = ideal
                if frame > 0, natural <= lastStart {
                    var best = -Float.infinity
                    let low = max(0, ideal - tolerance)
                    let high = min(lastStart, ideal + tolerance)
                    var candidate = low
                    while candidate <= high {
                        var sum: Float = 0
                        var index = 0
                        while index < hop {
                            sum += input[candidate + index] * input[natural + index]
                            index += 4
                        }
                        if sum > best {
                            best = sum
                            start = candidate
                        }
                        candidate += 2
                    }
                }
                let offset = frame * hop
                for index in 0..<window {
                    output[offset + index] += input[start + index] * shape[index]
                    weight[offset + index] += shape[index]
                }
                natural = start + hop
                frame += 1
            }
        }
        for index in 0..<outputCount where weight[index] > 0.001 {
            output[index] /= weight[index]
        }
        return Array(output[0..<outputCount])
    }

    /// The whole number of beats, a power of two, closest to how long a sound lasts,
    /// and how much to stretch it to land there.
    public static func fit(seconds: Double, tempo: Double) -> (beats: Int, ratio: Double) {
        let beats = max(0.001, seconds * tempo / 60)
        let exponent = min(6, max(0, (log2(beats)).rounded()))
        let target = Int(pow(2, exponent))
        return (target, Double(target) / beats)
    }
}
