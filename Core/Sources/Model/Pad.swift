import Foundation

/// How a pad responds to being pressed and released.
public enum PlayMode: String, Codable, Sendable, CaseIterable {
    /// Plays to the end no matter how long the pad is held.
    case oneShot
    /// Plays only while the pad is held.
    case gate
    /// Repeats while the pad is held.
    case loop
}

/// One of the twelve pads in a group. A pad without a sample is empty.
public struct Pad: Codable, Sendable, Hashable, Identifiable {
    public static let pitchRange = -24.0...24.0

    /// Position in the group, 0 through 11.
    public var index: Int
    public var sampleID: Sample.ID?
    public var playMode: PlayMode
    /// Transposition in semitones.
    public var pitch: Double
    /// Where playback starts and ends, as fractions of the sample length.
    public var trimStart: Double
    public var trimEnd: Double
    /// Pads sharing a choke group cut each other off. Nil means the pad chokes nothing.
    public var chokeGroup: Int?

    public var id: Int { index }
    public var isEmpty: Bool { sampleID == nil }

    /// Playback speed that produces `pitch`.
    public var pitchRatio: Double { pow(2, pitch / 12) }

    public init(
        index: Int,
        sampleID: Sample.ID? = nil,
        playMode: PlayMode = .oneShot,
        pitch: Double = 0,
        trimStart: Double = 0,
        trimEnd: Double = 1,
        chokeGroup: Int? = nil
    ) {
        self.index = index
        self.sampleID = sampleID
        self.playMode = playMode
        self.pitch = pitch
        self.trimStart = trimStart
        self.trimEnd = trimEnd
        self.chokeGroup = chokeGroup
    }
}
