import Foundation

/// One of the twelve pads in a group. A pad without a sample is empty.
public struct Pad: Codable, Sendable, Hashable, Identifiable {
    /// Position in the group, 0 through 11.
    public var index: Int
    public var sampleID: Sample.ID?

    public var id: Int { index }
    public var isEmpty: Bool { sampleID == nil }

    public init(index: Int, sampleID: Sample.ID? = nil) {
        self.index = index
        self.sampleID = sampleID
    }
}
