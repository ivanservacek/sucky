import Foundation

/// File names inside a project document package.
public enum ProjectPackageLayout {
    public static let fileExtension = "sucky"
    public static let projectFileName = "project.json"
    public static let samplesDirectoryName = "Samples"

    /// The container the app and its instrument plug-in both read and write.
    public static let sharedGroupIdentifier = "group.com.ivanservacek.sucky"

    /// Where the app leaves a copy of the open project for the plug-in to play.
    /// Nil when the shared container is unavailable, as in a build without the entitlement.
    public static var sharedKitURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: sharedGroupIdentifier)?
            .appending(path: "Kit.\(fileExtension)", directoryHint: .isDirectory)
    }

    public static func projectFileURL(in package: URL) -> URL {
        package.appending(path: projectFileName, directoryHint: .notDirectory)
    }

    public static func samplesDirectoryURL(in package: URL) -> URL {
        package.appending(path: samplesDirectoryName, directoryHint: .isDirectory)
    }
}
