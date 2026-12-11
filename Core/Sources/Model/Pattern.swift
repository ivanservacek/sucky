import Foundation

/// A sequence of notes for one group. Notes arrive with the Sequencer phase.
public struct Pattern: Codable, Sendable, Hashable, Identifiable {
    public static let barRange = 1...99

    public var id: UUID
    public var group: GroupID
    /// Length in bars, always within `barRange`.
    public var bars: Int {
        didSet { bars = Self.clamp(bars) }
    }

    public init(id: UUID = UUID(), group: GroupID, bars: Int = 1) {
        self.id = id
        self.group = group
        self.bars = Self.clamp(bars)
    }

    private static func clamp(_ bars: Int) -> Int {
        min(max(bars, barRange.lowerBound), barRange.upperBound)
    }
}
