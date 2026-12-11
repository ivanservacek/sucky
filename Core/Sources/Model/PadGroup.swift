/// A group of twelve pads (A, B, C or D).
///
/// Named `PadGroup` rather than `Group` so it never collides with `SwiftUI.Group`.
public struct PadGroup: Codable, Sendable, Hashable, Identifiable {
    public static let padCount = 12

    public var id: GroupID
    public var pads: [Pad]

    public init(id: GroupID, pads: [Pad]) {
        self.id = id
        self.pads = pads
    }

    /// A group with twelve empty pads.
    public static func empty(_ id: GroupID) -> PadGroup {
        PadGroup(id: id, pads: (0..<padCount).map { Pad(index: $0) })
    }
}
