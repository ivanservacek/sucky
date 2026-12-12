import AudioEngine
import Foundation
import Model
import Sequencer
import Storage

/// Projects: every beat is a package in one folder, in iCloud Drive when that is available.
extension DeviceState {
    private static let lastProjectKey = "lastProject"

    /// Where the single project of older versions was kept.
    private nonisolated static var legacyPackageURL: URL {
        URL.applicationSupportDirectory.appending(path: "Current.\(ProjectPackageLayout.fileExtension)", directoryHint: .isDirectory)
    }

    /// Finds the projects folder. Asking for the iCloud container can take a while, so this runs off the main actor.
    @concurrent
    private nonisolated static func resolveLibrary() async -> (library: ProjectLibrary, isCloud: Bool) {
        let files = FileManager.default
        let local = ProjectLibrary(directory: URL.documentsDirectory)
        try? files.createDirectory(at: local.directory, withIntermediateDirectories: true)
        if files.fileExists(atPath: legacyPackageURL.path(percentEncoded: false)) {
            let name = (try? ProjectStore.load(from: legacyPackageURL))?.project.name ?? "First Beat"
            _ = try? local.adopt(legacyPackageURL, named: name)
        }
        guard let container = files.url(forUbiquityContainerIdentifier: nil) else { return (local, false) }
        let cloud = ProjectLibrary(directory: container.appending(path: "Documents", directoryHint: .isDirectory))
        try? files.createDirectory(at: cloud.directory, withIntermediateDirectories: true)
        // Projects made before iCloud Drive was switched on move up once.
        for package in local.packages() {
            let target = cloud.packageURL(named: cloud.unusedName(startingWith: ProjectLibrary.name(of: package)))
            try? files.setUbiquitous(true, itemAt: package, destinationURL: target)
        }
        for package in cloud.packages() {
            try? files.startDownloadingUbiquitousItem(at: package)
        }
        return (cloud, true)
    }

    @concurrent
    private nonisolated static func list(_ library: ProjectLibrary) async -> [URL] {
        library.packages()
    }

    @concurrent
    private nonisolated static func duplicate(_ package: URL, in library: ProjectLibrary) async -> URL? {
        try? library.duplicate(package)
    }

    @concurrent
    private nonisolated static func delete(_ package: URL, in library: ProjectLibrary) async -> Bool {
        (try? library.delete(package)) != nil
    }

    /// Opens the project used last, or the first one, or starts a new one when the folder is empty.
    func openLibrary() async {
        let resolved = await Self.resolveLibrary()
        library = resolved.library
        isCloudLibrary = resolved.isCloud
        let packages = await Self.list(resolved.library)
        let last = UserDefaults.standard.string(forKey: Self.lastProjectKey)
        let wanted = packages.first { ProjectLibrary.name(of: $0) == last } ?? packages.first
        var opened = false
        if let wanted {
            opened = await load(wanted)
        }
        if !opened {
            startFresh(named: String(localized: "First Beat"))
            await saveNow()
        }
        await refreshProjectNames()
    }

    private func refreshProjectNames() async {
        guard let library else { return }
        projectNames = await Self.list(library).map(ProjectLibrary.name(of:))
    }

    /// Replaces everything in memory with the project in `package`.
    private func load(_ package: URL) async -> Bool {
        guard let saved = await Self.loadSaved(from: package) else { return false }
        if isPlaying { togglePlay() }
        project = saved.project
        project.name = ProjectLibrary.name(of: package)
        currentPackage = package
        adoptSounds(stored: saved.audio)
        savedFiles = Set(saved.audio.keys)
        recordingCount = project.samples.count
        return true
    }

    private func startFresh(named base: String) {
        guard let library else { return }
        if isPlaying { togglePlay() }
        let name = library.unusedName(startingWith: base)
        project = FactoryKit.project(name: name)
        currentPackage = library.packageURL(named: name)
        adoptSounds(stored: [:])
        savedFiles = []
        recordingCount = 0
    }

    /// Common tail of opening any project: sounds in memory, a clean history, the engine in step.
    private func adoptSounds(stored: [String: SampleBuffer]) {
        buffers = [:]
        peaks = [:]
        history = UndoStack()
        selectedStep = 0
        // Runs once this project is fully in place, so the plug-in follows project switches.
        Task { await publishKit() }
        for sample in project.samples {
            if let buffer = factoryBuffers[sample.fileName] ?? stored[sample.fileName] {
                install(buffer, for: sample.id)
            }
        }
        syncEngine()
        UserDefaults.standard.set(project.name, forKey: Self.lastProjectKey)
    }

    /// The open project's place in the list, counting from one.
    var projectPosition: Int {
        (projectNames.firstIndex(of: project.name) ?? 0) + 1
    }

    func newProject() {
        deleteArmed = false
        Task {
            await saveNow()
            startFresh(named: String(localized: "Beat"))
            await saveNow()
            await refreshProjectNames()
            say(project.name, String(localized: "New project with the kit"))
        }
    }

    func duplicateProject() {
        deleteArmed = false
        Task {
            await saveNow()
            guard let library, let package = currentPackage,
                  let copy = await Self.duplicate(package, in: library),
                  await load(copy)
            else {
                say(String(localized: "Files"), String(localized: "Could not copy the project"))
                return
            }
            await refreshProjectNames()
            say(project.name, String(localized: "Copy made. You are in it"))
        }
    }

    func stepProject(by offset: Int) {
        deleteArmed = false
        Task {
            await saveNow()
            guard let library else { return }
            let packages = await Self.list(library)
            guard packages.count > 1, let index = packages.firstIndex(where: { ProjectLibrary.name(of: $0) == project.name }) else {
                say(project.name, String(localized: "This is the only project"))
                return
            }
            let next = packages[(((index + offset) % packages.count) + packages.count) % packages.count]
            if await load(next) {
                await refreshProjectNames()
                say(String(localized: "Project \(projectPosition) of \(projectNames.count)"), project.name)
            } else {
                say(String(localized: "Files"), String(localized: "Could not open that project"))
            }
        }
    }

    /// Two taps, so a project never disappears by accident; even then it is only moved aside.
    func deleteProject() {
        guard deleteArmed else {
            deleteArmed = true
            say(project.name, String(localized: "Tap delete again to remove"))
            return
        }
        deleteArmed = false
        Task {
            pendingSave?.cancel()
            await saveNow()
            guard let library, let package = currentPackage, await Self.delete(package, in: library) else {
                say(String(localized: "Files"), String(localized: "Could not delete the project"))
                return
            }
            let remaining = await Self.list(library)
            var opened = false
            if let next = remaining.first {
                opened = await load(next)
            }
            if !opened {
                startFresh(named: String(localized: "Beat"))
                await saveNow()
            }
            await refreshProjectNames()
            say(String(localized: "Files"), String(localized: "Moved to Deleted Projects"))
        }
    }

    // MARK: Sharing with the instrument plug-in

    /// Leaves a copy of the open project where the plug-in looks for it, so the pads
    /// play the same sounds inside other music apps. Runs with every save; sound files
    /// already there are not written again.
    func publishKit() async {
        guard let url = ProjectPackageLayout.sharedKitURL else { return }
        let snapshot = project.withoutUnusedSamples()
        var audio: [String: StoredAudio] = [:]
        for sample in snapshot.samples where !publishedFiles.contains(sample.fileName) && !sample.fileName.hasPrefix("factory-") {
            guard let buffer = buffers[sample.id] else { continue }
            audio[sample.fileName] = StoredAudio(samples: buffer.copySamples(), sampleRate: buffer.sampleRate)
        }
        if let removed = await Self.writeKit(snapshot, audio: audio, to: url) {
            publishedFiles.formUnion(audio.keys)
            publishedFiles.subtract(removed)
        }
    }

    /// Returns the sound files cleared out of the kit, or nil when the write failed.
    @concurrent
    private nonisolated static func writeKit(_ project: Project, audio: [String: StoredAudio], to url: URL) async -> [String]? {
        guard (try? ProjectStore.save(project, audio: audio, to: url)) != nil else { return nil }
        return ProjectLibrary.removeOrphans(in: url, keeping: Set(project.samples.map(\.fileName)))
    }
}
