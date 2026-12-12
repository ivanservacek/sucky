import Foundation
import Model

/// The folder that holds every project package, on this device or in iCloud Drive.
public struct ProjectLibrary: Sendable {
    /// Deleted projects are moved here, so a slip of the finger can be put right in the Files app.
    public static let deletedFolderName = "Deleted Projects"

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    /// Every project in the folder, in the order a person would read the names.
    public func packages() -> [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        return contents
            .filter { $0.pathExtension == ProjectPackageLayout.fileExtension }
            .sorted { Self.name(of: $0).localizedStandardCompare(Self.name(of: $1)) == .orderedAscending }
    }

    public static func name(of package: URL) -> String {
        package.deletingPathExtension().lastPathComponent
    }

    public func packageURL(named name: String) -> URL {
        directory.appending(path: "\(name).\(ProjectPackageLayout.fileExtension)", directoryHint: .isDirectory)
    }

    /// `base` if no project has that name yet, otherwise `base 2`, `base 3` and so on.
    public func unusedName(startingWith base: String) -> String {
        let taken = Set(packages().map { Self.name(of: $0).lowercased() })
        let clean = base.replacing("/", with: "-").replacing(":", with: "-")
        guard taken.contains(clean.lowercased()) else { return clean }
        var number = 2
        while taken.contains("\(clean) \(number)".lowercased()) { number += 1 }
        return "\(clean) \(number)"
    }

    /// Copies a project under a new name and returns the copy.
    public func duplicate(_ package: URL) throws -> URL {
        let copy = packageURL(named: unusedName(startingWith: Self.name(of: package)))
        try Self.coordinate(reading: package) { source in
            try FileManager.default.copyItem(at: source, to: copy)
        }
        return copy
    }

    /// Moves a project into the deleted folder instead of destroying it.
    public func delete(_ package: URL) throws {
        let folder = directory.appending(path: Self.deletedFolderName, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var target = folder.appending(path: package.lastPathComponent, directoryHint: .isDirectory)
        var number = 2
        while FileManager.default.fileExists(atPath: target.path(percentEncoded: false)) {
            target = folder.appending(path: "\(Self.name(of: package)) \(number).\(ProjectPackageLayout.fileExtension)", directoryHint: .isDirectory)
            number += 1
        }
        let destination = target
        try Self.coordinate(writing: package) { source in
            try FileManager.default.moveItem(at: source, to: destination)
        }
    }

    /// Brings a project saved by an older version of the app into the library.
    @discardableResult
    public func adopt(_ legacy: URL, named name: String) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let target = packageURL(named: unusedName(startingWith: name))
        try FileManager.default.moveItem(at: legacy, to: target)
        return target
    }

    /// Deletes sample files the project no longer refers to and returns their names.
    @discardableResult
    public static func removeOrphans(in package: URL, keeping fileNames: Set<String>) -> [String] {
        let samples = ProjectPackageLayout.samplesDirectoryURL(in: package)
        let contents = (try? FileManager.default.contentsOfDirectory(at: samples, includingPropertiesForKeys: nil)) ?? []
        var removed: [String] = []
        for url in contents where !fileNames.contains(url.lastPathComponent) {
            if (try? FileManager.default.removeItem(at: url)) != nil {
                removed.append(url.lastPathComponent)
            }
        }
        return removed
    }

    // MARK: Coordinated access

    /// Reads while no other process, such as the iCloud sync service, is writing the item.
    public static func coordinate<Result>(reading url: URL, _ body: (URL) throws -> Result) throws -> Result {
        var coordinationError: NSError?
        var outcome: Swift.Result<Result, any Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { granted in
            outcome = Swift.Result { try body(granted) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw CocoaError(.fileReadUnknown) }
        return try outcome.get()
    }

    /// Writes while no other process is reading or writing the item.
    public static func coordinate<Result>(writing url: URL, _ body: (URL) throws -> Result) throws -> Result {
        var coordinationError: NSError?
        var outcome: Swift.Result<Result, any Error>?
        NSFileCoordinator().coordinate(writingItemAt: url, options: [], error: &coordinationError) { granted in
            outcome = Swift.Result { try body(granted) }
        }
        if let coordinationError { throw coordinationError }
        guard let outcome else { throw CocoaError(.fileWriteUnknown) }
        return try outcome.get()
    }

    /// When two devices changed a project while apart, keeps the version the system chose
    /// as current and clears the others, so the project opens instead of staying in conflict.
    public static func resolveConflicts(at package: URL) {
        let file = ProjectPackageLayout.projectFileURL(in: package)
        guard let conflicts = NSFileVersion.unresolvedConflictVersionsOfItem(at: file), !conflicts.isEmpty else { return }
        for version in conflicts {
            version.isResolved = true
        }
        try? NSFileVersion.removeOtherVersionsOfItem(at: file)
    }
}

extension ProjectStore {
    /// `save` under file coordination; use this for anything inside a `ProjectLibrary`.
    public static func coordinatedSave(_ project: Project, audio: [String: StoredAudio], to package: URL) throws {
        try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
        try ProjectLibrary.coordinate(writing: package) { url in
            try save(project, audio: audio, to: url)
        }
    }

    /// `load` under file coordination; use this for anything inside a `ProjectLibrary`.
    public static func coordinatedLoad(from package: URL) throws -> (project: Project, audio: [String: StoredAudio]) {
        ProjectLibrary.resolveConflicts(at: package)
        return try ProjectLibrary.coordinate(reading: package) { url in
            try load(from: url)
        }
    }
}
