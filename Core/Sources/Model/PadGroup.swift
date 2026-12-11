import Foundation

/// What a group's performance fader controls.
public enum FaderTarget: String, Codable, Sendable, CaseIterable {
    case level, pitch, filter, send
}

/// A group of twelve pads (A, B, C or D) with its own mixer settings.
///
/// Named `PadGroup` rather than `Group` so it never collides with `SwiftUI.Group`.
public struct PadGroup: Codable, Sendable, Hashable, Identifiable {
    public static let padCount = 12

    public var id: GroupID
    public var pads: [Pad]
    /// All four run from 0 to 1. Pitch is centered at 0.5; the filter is fully open at 1.
    public var level: Double
    public var pitch: Double
    public var filter: Double
    public var send: Double
    public var faderTarget: FaderTarget

    public init(
        id: GroupID,
        pads: [Pad],
        level: Double = 0.8,
        pitch: Double = 0.5,
        filter: Double = 1,
        send: Double = 0,
        faderTarget: FaderTarget = .level
    ) {
        self.id = id
        self.pads = pads
        self.level = level
        self.pitch = pitch
        self.filter = filter
        self.send = send
        self.faderTarget = faderTarget
    }

    /// Projects saved before the mixer existed open with the defaults.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(GroupID.self, forKey: .id),
            pads: try container.decode([Pad].self, forKey: .pads),
            level: try container.decodeIfPresent(Double.self, forKey: .level) ?? 0.8,
            pitch: try container.decodeIfPresent(Double.self, forKey: .pitch) ?? 0.5,
            filter: try container.decodeIfPresent(Double.self, forKey: .filter) ?? 1,
            send: try container.decodeIfPresent(Double.self, forKey: .send) ?? 0,
            faderTarget: try container.decodeIfPresent(FaderTarget.self, forKey: .faderTarget) ?? .level
        )
    }

    /// The fader moves the group one octave down or up around the center.
    public var pitchRatio: Double { pow(2, (pitch - 0.5) * 2) }

    /// The value the fader shows and changes for a target.
    public subscript(target: FaderTarget) -> Double {
        get {
            switch target {
            case .level: level
            case .pitch: pitch
            case .filter: filter
            case .send: send
            }
        }
        set {
            let value = min(1, max(0, newValue))
            switch target {
            case .level: level = value
            case .pitch: pitch = value
            case .filter: filter = value
            case .send: send = value
            }
        }
    }

    /// A group with twelve empty pads.
    public static func empty(_ id: GroupID) -> PadGroup {
        PadGroup(id: id, pads: (0..<padCount).map { Pad(index: $0) })
    }
}
