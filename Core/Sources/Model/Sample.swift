import Foundation

/// A reference to an audio file stored inside the project package.
public struct Sample: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var name: String
    /// File name relative to the project's samples directory.
    public var fileName: String

    public init(id: UUID = UUID(), name: String, fileName: String) {
        self.id = id
        self.name = name
        self.fileName = fileName
    }
}
