import Foundation

/// The effect all groups can send into.
public enum SendEffectKind: String, Codable, Sendable, CaseIterable {
    case delay, reverb, drive, chorus
}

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
    public var sendEffect: SendEffectKind
    /// Group A turns the other groups down while it plays.
    public var ducking: Bool
    public var compressor: Bool
    public var ambient: AmbientSettings

    /// Projects saved before effects existed open with the defaults.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            tempo: try container.decode(Double.self, forKey: .tempo),
            groups: try container.decode([PadGroup].self, forKey: .groups),
            samples: try container.decode([Sample].self, forKey: .samples),
            patterns: try container.decode([Pattern].self, forKey: .patterns),
            scenes: try container.decode([SongScene].self, forKey: .scenes),
            sendEffect: try container.decodeIfPresent(SendEffectKind.self, forKey: .sendEffect) ?? .delay,
            ducking: try container.decodeIfPresent(Bool.self, forKey: .ducking) ?? false,
            compressor: try container.decodeIfPresent(Bool.self, forKey: .compressor) ?? true,
            ambient: try container.decodeIfPresent(AmbientSettings.self, forKey: .ambient) ?? AmbientSettings()
        )
    }

    public init(
        id: UUID = UUID(),
        name: String,
        tempo: Double = Project.defaultTempo,
        groups: [PadGroup] = GroupID.allCases.map(PadGroup.empty),
        samples: [Sample] = [],
        patterns: [Pattern] = [],
        scenes: [SongScene] = [],
        sendEffect: SendEffectKind = .delay,
        ducking: Bool = false,
        compressor: Bool = true,
        ambient: AmbientSettings = AmbientSettings()
    ) {
        self.id = id
        self.name = name
        self.tempo = tempo
        self.groups = groups
        self.samples = samples
        self.patterns = patterns
        self.scenes = scenes
        self.sendEffect = sendEffect
        self.ducking = ducking
        self.compressor = compressor
        self.ambient = ambient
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

extension Project {
    public func pattern(for group: GroupID) -> Pattern? {
        patterns.first { $0.group == group }
    }

    /// Changes the group's pattern, creating a one-bar pattern first if it has none.
    public mutating func editPattern(for group: GroupID, _ change: (inout Pattern) -> Void) {
        if let index = patterns.firstIndex(where: { $0.group == group }) {
            change(&patterns[index])
        } else {
            var pattern = Pattern(group: group)
            change(&pattern)
            patterns.append(pattern)
        }
    }
}
