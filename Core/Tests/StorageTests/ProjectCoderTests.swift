import Foundation
import Testing
import Model
@testable import Storage

@Suite struct ProjectCoderTests {
    @Test func roundTrip() throws {
        let project = Project(name: "Stored", tempo: 87)
        let decoded = try ProjectCoder.decode(ProjectCoder.encode(project))
        #expect(decoded == project)
    }

    @Test func outputIsStable() throws {
        let project = Project(name: "Stable")
        #expect(try ProjectCoder.encode(project) == ProjectCoder.encode(project))
    }

    @Test func packageLayout() {
        let package = URL(filePath: "/tmp/Beat.sucky", directoryHint: .isDirectory)
        #expect(ProjectPackageLayout.projectFileURL(in: package).lastPathComponent == "project.json")
        #expect(ProjectPackageLayout.samplesDirectoryURL(in: package).lastPathComponent == "Samples")
    }
}
