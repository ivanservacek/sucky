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
    /// The scene being played and edited.
    public var currentScene = 0
    /// Plays the scenes one after another instead of looping the current one.
    public var songMode = false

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
        currentScene = try container.decodeIfPresent(Int.self, forKey: .currentScene) ?? 0
        songMode = try container.decodeIfPresent(Bool.self, forKey: .songMode) ?? false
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
    /// The project without sounds no pad plays any more, as it should be written to disk.
    /// The live project keeps them, so undo can still bring a replaced sound back.
    public func withoutUnusedSamples() -> Project {
        let used = Set(groups.flatMap(\.pads).compactMap(\.sampleID))
        var copy = self
        copy.samples.removeAll { !used.contains($0.id) }
        return copy
    }

    public func sample(_ id: Sample.ID?) -> Sample? {
        guard let id else { return nil }
        return samples.first { $0.id == id }
    }
}

extension Project {
    public static let sceneCount = 4

    /// The pattern the group plays in the current scene.
    public func pattern(for group: GroupID) -> Pattern? {
        pattern(for: group, inScene: currentScene)
    }

    /// A project that never used scenes keeps one pattern per group; that is scene one.
    public func pattern(for group: GroupID, inScene index: Int) -> Pattern? {
        guard !scenes.isEmpty else {
            return index == 0 ? patterns.first { $0.group == group } : nil
        }
        guard scenes.indices.contains(index), let id = scenes[index].patternIDs[group] else { return nil }
        return patterns.first { $0.id == id }
    }

    public func patterns(inScene index: Int) -> [Pattern] {
        GroupID.allCases.compactMap { pattern(for: $0, inScene: index) }
    }

    public func sceneHasNotes(_ index: Int) -> Bool {
        patterns(inScene: index).contains { !$0.notes.isEmpty }
    }

    /// Changes the group's pattern in the current scene, creating a one-bar pattern first if it has none.
    public mutating func editPattern(for group: GroupID, _ change: (inout Pattern) -> Void) {
        if let id = pattern(for: group)?.id, let index = patterns.firstIndex(where: { $0.id == id }) {
            change(&patterns[index])
        } else {
            var pattern = Pattern(group: group)
            change(&pattern)
            patterns.append(pattern)
            if !scenes.isEmpty, scenes.indices.contains(currentScene) {
                scenes[currentScene].patternIDs[group] = pattern.id
            }
        }
    }

    /// Turns the single set of patterns of an older project into scene one of four.
    private mutating func prepareScenes() {
        guard scenes.count < Self.sceneCount else { return }
        if scenes.isEmpty {
            var first = SongScene()
            for group in GroupID.allCases {
                first.patternIDs[group] = patterns.first { $0.group == group }?.id
            }
            scenes = [first]
        }
        while scenes.count < Self.sceneCount {
            scenes.append(SongScene())
        }
    }

    public mutating func selectScene(_ index: Int) {
        prepareScenes()
        currentScene = min(max(0, index), Self.sceneCount - 1)
    }

    /// Replaces a scene with a copy of another, so a variation starts from what already plays.
    public mutating func copyScene(from source: Int, to target: Int) {
        prepareScenes()
        guard scenes.indices.contains(source), scenes.indices.contains(target), source != target else { return }
        let replaced = Set(scenes[target].patternIDs.values)
        patterns.removeAll { replaced.contains($0.id) }
        var copy = SongScene()
        for pattern in patterns(inScene: source) {
            var duplicate = pattern
            duplicate.id = UUID()
            patterns.append(duplicate)
            copy.patternIDs[pattern.group] = duplicate.id
        }
        scenes[target] = copy
    }
}
