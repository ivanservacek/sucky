import Foundation
import Model

/// Audio as it is stored on disk.
public struct StoredAudio: Sendable, Equatable {
    public var samples: [Float]
    public var sampleRate: Double

    public init(samples: [Float], sampleRate: Double) {
        self.samples = samples
        self.sampleRate = sampleRate
    }
}

/// Reads and writes a project package: one JSON file plus the user's samples.
public enum ProjectStore {
    /// Writes the project and any audio handed in, keyed by sample file name.
    /// Audio files already in the package are left as they are.
    public static func save(_ project: Project, audio: [String: StoredAudio], to package: URL) throws {
        let samplesDirectory = ProjectPackageLayout.samplesDirectoryURL(in: package)
        try FileManager.default.createDirectory(at: samplesDirectory, withIntermediateDirectories: true)
        for (fileName, stored) in audio {
            let url = samplesDirectory.appending(path: fileName, directoryHint: .notDirectory)
            try WaveFile.encode(samples: stored.samples, sampleRate: stored.sampleRate).write(to: url, options: .atomic)
        }
        try ProjectCoder.encode(project).write(to: ProjectPackageLayout.projectFileURL(in: package), options: .atomic)
    }

    /// Loads the project and every sample file it still refers to.
    public static func load(from package: URL) throws -> (project: Project, audio: [String: StoredAudio]) {
        let project = try ProjectCoder.decode(Data(contentsOf: ProjectPackageLayout.projectFileURL(in: package)))
        let samplesDirectory = ProjectPackageLayout.samplesDirectoryURL(in: package)
        var audio: [String: StoredAudio] = [:]
        for sample in project.samples {
            let url = samplesDirectory.appending(path: sample.fileName, directoryHint: .notDirectory)
            guard let data = try? Data(contentsOf: url), let decoded = try? WaveFile.decode(data) else { continue }
            audio[sample.fileName] = StoredAudio(samples: decoded.samples, sampleRate: decoded.sampleRate)
        }
        return (project, audio)
    }
}
