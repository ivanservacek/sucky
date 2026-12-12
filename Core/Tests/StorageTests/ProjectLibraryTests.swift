import Foundation
import Model
import Testing
@testable import Storage

@Suite struct ProjectLibraryTests {
    private func makeLibrary() throws -> ProjectLibrary {
        let directory = FileManager.default.temporaryDirectory.appending(path: "library-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return ProjectLibrary(directory: directory)
    }

    private func save(_ name: String, in library: ProjectLibrary, audio: [String: StoredAudio] = [:]) throws -> URL {
        let url = library.packageURL(named: name)
        try ProjectStore.coordinatedSave(Project(name: name), audio: audio, to: url)
        return url
    }

    @Test func listsProjectsInReadingOrderAndFindsFreeNames() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.directory) }
        for name in ["Beat 10", "Beat 2", "Beat"] {
            _ = try save(name, in: library)
        }
        #expect(library.packages().map(ProjectLibrary.name(of:)) == ["Beat", "Beat 2", "Beat 10"])
        #expect(library.unusedName(startingWith: "Beat") == "Beat 3")
        #expect(library.unusedName(startingWith: "Other") == "Other")
        #expect(library.unusedName(startingWith: "a/b") == "a-b")
    }

    @Test func duplicateCopiesEverythingAndDeleteKeepsTheProjectRecoverable() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.directory) }
        let audio = ["rec-1.wav": StoredAudio(samples: [0.25, -0.25], sampleRate: 48_000)]
        var project = Project(name: "Beat")
        project.samples = [Sample(name: "Rec", fileName: "rec-1.wav")]
        let original = library.packageURL(named: "Beat")
        try ProjectStore.coordinatedSave(project, audio: audio, to: original)

        let copy = try library.duplicate(original)
        #expect(ProjectLibrary.name(of: copy) == "Beat 2")
        #expect(try ProjectStore.coordinatedLoad(from: copy).audio == audio)

        try library.delete(original)
        #expect(library.packages().map(ProjectLibrary.name(of:)) == ["Beat 2"])
        let rescued = library.directory.appending(path: "\(ProjectLibrary.deletedFolderName)/Beat.sucky")
        #expect(try ProjectStore.load(from: rescued).project.id == project.id)
    }

    @Test func orphanedSampleFilesAreRemovedAndNamed() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.directory) }
        let audio = [
            "keep.wav": StoredAudio(samples: [0.1], sampleRate: 48_000),
            "gone.wav": StoredAudio(samples: [0.2], sampleRate: 48_000),
        ]
        let package = try save("Beat", in: library, audio: audio)
        #expect(ProjectLibrary.removeOrphans(in: package, keeping: ["keep.wav"]) == ["gone.wav"])
        let left = try FileManager.default.contentsOfDirectory(atPath: ProjectPackageLayout.samplesDirectoryURL(in: package).path(percentEncoded: false))
        #expect(left == ["keep.wav"])
    }

    @Test func olderSingleProjectMovesIntoTheLibrary() throws {
        let library = try makeLibrary()
        defer { try? FileManager.default.removeItem(at: library.directory) }
        let legacy = FileManager.default.temporaryDirectory.appending(path: "Current-\(UUID().uuidString).sucky", directoryHint: .isDirectory)
        try ProjectStore.save(Project(name: "First Beat"), audio: [:], to: legacy)
        let adopted = try library.adopt(legacy, named: "First Beat")
        #expect(ProjectLibrary.name(of: adopted) == "First Beat")
        #expect(!FileManager.default.fileExists(atPath: legacy.path(percentEncoded: false)))
        #expect(try ProjectStore.coordinatedLoad(from: adopted).project.name == "First Beat")
    }
}
