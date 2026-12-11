import Foundation

/// File names inside a project document package.
public enum ProjectPackageLayout {
    public static let fileExtension = "sucky"
    public static let projectFileName = "project.json"
    public static let samplesDirectoryName = "Samples"

    public static func projectFileURL(in package: URL) -> URL {
        package.appending(path: projectFileName, directoryHint: .notDirectory)
    }

    public static func samplesDirectoryURL(in package: URL) -> URL {
        package.appending(path: samplesDirectoryName, directoryHint: .isDirectory)
    }
}
