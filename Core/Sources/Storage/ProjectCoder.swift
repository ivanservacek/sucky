import Foundation
import Model

/// Encodes and decodes the project JSON stored in a document package.
public enum ProjectCoder {
    public static func encode(_ project: Project) throws -> Data {
        let encoder = JSONEncoder()
        // Stable output keeps iCloud diffs and version control readable.
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(project)
    }

    public static func decode(_ data: Data) throws -> Project {
        try JSONDecoder().decode(Project.self, from: data)
    }
}
