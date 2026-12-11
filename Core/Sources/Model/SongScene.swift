import Foundation

/// A scene selects at most one pattern per group.
///
/// Named `SongScene` rather than `Scene` so it never collides with `SwiftUI.Scene`.
public struct SongScene: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var patternIDs: [GroupID: Pattern.ID]

    public init(id: UUID = UUID(), patternIDs: [GroupID: Pattern.ID] = [:]) {
        self.id = id
        self.patternIDs = patternIDs
    }
}
