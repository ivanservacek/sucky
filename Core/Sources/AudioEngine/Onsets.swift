import Foundation

/// Finds where the hits in a recording begin, so it can be cut between them.
public enum Onsets {
    /// Start points as fractions of the whole sound, in order, always beginning with 0.
    /// When the sound has more hits than `limit`, the loudest ones win.
    public static func find(in samples: [Float], sampleRate: Double, limit: Int) -> [Double] {
        let hop = 256
        let count = samples.count / hop
        guard count > 16, limit > 1, sampleRate > 0 else { return [0] }
        // Loudness of each short stretch.
        var energy = [Float](repeating: 0, count: count)
        for index in 0..<count {
            var sum: Float = 0
            for frame in index * hop..<(index + 1) * hop {
                sum += samples[frame] * samples[frame]
            }
            energy[index] = (sum / Float(hop)).squareRoot()
        }
        let peak = energy.max() ?? 0
        guard peak > 0.001 else { return [0] }
        // Hits closer together than this are one hit.
        let gap = max(1, Int(0.06 * sampleRate / Double(hop)))
        let history = 8
        var candidates: [(index: Int, strength: Float)] = []
        var index = 1
        while index < count {
            let from = max(0, index - history)
            let before = energy[from..<index].reduce(0, +) / Float(index - from)
            let rise = energy[index] - before
            // A hit is a jump well above what came just before, not merely a loud stretch.
            if rise > peak * 0.12, energy[index] > before * 1.8 {
                // The jump may have begun in the stretch before; start the slice there
                // so the front of the hit is not cut off.
                let began = energy[index - 1] > before * 1.2 ? index - 1 : index
                candidates.append((began, rise))
                index += gap
            } else {
                index += 1
            }
        }
        candidates.removeAll { $0.index < gap }
        if candidates.count > limit - 1 {
            candidates = Array(candidates.sorted { $0.strength > $1.strength }.prefix(limit - 1))
        }
        let starts = [0] + candidates.map(\.index).sorted()
        return starts.map { Double($0 * hop) / Double(samples.count) }
    }
}
