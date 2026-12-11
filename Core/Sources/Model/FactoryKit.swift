import Foundation

/// The sounds every new project starts with, so the first tap makes sound.
///
/// The audio itself is synthesized by the engine, so the kit ships no recordings.
public enum FactoryKit {
    public enum Voice: String, Codable, Sendable, CaseIterable {
        case kick, snare, clap, hat, openHat, tom, rim, cowbell, bass, stab, blip, noise

        /// Name shown on the pad and in the display. Sample names are data, not translated UI.
        public var displayName: String {
            switch self {
            case .openHat: "Open Hat"
            default: rawValue.capitalized
            }
        }

        public var fileName: String { "factory-\(rawValue).wav" }
    }

    /// A ready project: group A holds the kit, the other groups are empty.
    public static func project(name: String) -> Project {
        let samples = Voice.allCases.map { Sample(name: $0.displayName, fileName: $0.fileName) }
        var project = Project(name: name, samples: samples)
        if let index = project.groups.firstIndex(where: { $0.id == .a }) {
            for (padIndex, sample) in samples.enumerated() where padIndex < PadGroup.padCount {
                project.groups[index].pads[padIndex].sampleID = sample.id
            }
        }
        return project
    }
}
