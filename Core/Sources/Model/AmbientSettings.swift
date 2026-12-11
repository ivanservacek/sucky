import Foundation

/// The key grains are allowed to wander in.
public enum AmbientScale: String, Codable, Sendable, CaseIterable {
    case minor, major, pentatonic

    /// Semitone offsets a grain may jump to and still sound in key.
    public var semitones: [Int] {
        switch self {
        case .minor: [0, 3, 7, 10, 12, -5]
        case .major: [0, 4, 7, 11, 12, -5]
        case .pentatonic: [0, 3, 5, 7, 10, 12]
        }
    }

    public var ratios: [Double] {
        semitones.map { pow(2, Double($0) / 12) }
    }
}

/// One drone layer: a pad's sample frozen into a cloud of grains.
public struct AmbientLayer: Codable, Sendable, Hashable {
    public var group: GroupID
    public var pad: Int

    public init(group: GroupID, pad: Int) {
        self.group = group
        self.pad = pad
    }
}

/// Everything Dark Ambient mode remembers. All knob values run from 0 to 1.
public struct AmbientSettings: Codable, Sendable, Hashable {
    public static let layerCount = 4
    /// Each layer sits on its own interval: root, an octave down, a fifth and an octave up.
    public static let layerSemitones = [0, -12, 7, 12]

    /// Always four entries; nil is an empty layer.
    public var layers: [AmbientLayer?]
    /// The one macro for overall movement.
    public var drift: Double
    public var grain: Double
    public var density: Double
    public var spray: Double
    public var shimmer: Double
    public var sub: Double
    public var space: Double
    public var reverse: Double
    public var scale: AmbientScale

    public init(
        layers: [AmbientLayer?] = Array(repeating: nil, count: AmbientSettings.layerCount),
        drift: Double = 0.5,
        grain: Double = 0.6,
        density: Double = 0.45,
        spray: Double = 0.4,
        shimmer: Double = 0.3,
        sub: Double = 0.3,
        space: Double = 0.6,
        reverse: Double = 0.2,
        scale: AmbientScale = .minor
    ) {
        self.layers = layers
        self.drift = drift
        self.grain = grain
        self.density = density
        self.spray = spray
        self.shimmer = shimmer
        self.sub = sub
        self.space = space
        self.reverse = reverse
        self.scale = scale
    }

    public var isEmpty: Bool { layers.allSatisfy { $0 == nil } }

    /// Grain length in seconds: 50 milliseconds up to a second and a half.
    public var grainSeconds: Double { 0.05 * pow(30, grain) }

    /// Grains per second in each layer: 2 up to 40.
    public var grainsPerSecond: Double { 2 * pow(20, density) }

    public static func pitchRatio(forLayer index: Int) -> Double {
        pow(2, Double(layerSemitones[index % layerSemitones.count]) / 12)
    }
}
