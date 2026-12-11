import Foundation

/// The root of everything the user makes. One project is one document.
public struct Project: Codable, Sendable, Hashable, Identifiable {
    public static let defaultTempo = 120.0

    public var id: UUID
    public var name: String
    /// Tempo in beats per minute.
    public var tempo: Double
    public var groups: [PadGroup]
    public var samples: [Sample]
    public var patterns: [Pattern]
    public var scenes: [SongScene]

    public init(
        id: UUID = UUID(),
        name: String,
        tempo: Double = Project.defaultTempo,
        groups: [PadGroup] = GroupID.allCases.map(PadGroup.empty),
        samples: [Sample] = [],
        patterns: [Pattern] = [],
        scenes: [SongScene] = []
    ) {
        self.id = id
        self.name = name
        self.tempo = tempo
        self.groups = groups
        self.samples = samples
        self.patterns = patterns
        self.scenes = scenes
    }

    public func group(_ id: GroupID) -> PadGroup? {
        groups.first { $0.id == id }
    }
}

extension Project {
    public func sample(_ id: Sample.ID?) -> Sample? {
        guard let id else { return nil }
        return samples.first { $0.id == id }
    }
}
