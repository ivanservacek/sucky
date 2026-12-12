import AudioEngine
import Foundation
import Storage
import SwiftData

/// One recorded or imported sound, kept so any project can use it again.
@Model
final class LibrarySound {
    var name: String
    /// File name inside the library's folder.
    var fileName: String
    var added: Date

    init(name: String, fileName: String, added: Date = .now) {
        self.name = name
        self.fileName = fileName
        self.added = added
    }
}

/// The sound library: a small database of names beside a folder of audio files.
final class SoundLibrary {
    private let container: ModelContainer?
    private let folder: URL

    init() {
        container = try? ModelContainer(for: LibrarySound.self)
        folder = URL.applicationSupportDirectory.appending(path: "Sounds", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    /// Oldest first, so a sound keeps its place in the list as new ones arrive.
    func all() -> [LibrarySound] {
        guard let container else { return [] }
        let descriptor = FetchDescriptor<LibrarySound>(sortBy: [SortDescriptor(\.added)])
        return (try? container.mainContext.fetch(descriptor)) ?? []
    }

    func add(_ buffer: SampleBuffer, named name: String) {
        guard let container else { return }
        let sound = LibrarySound(name: name, fileName: "\(UUID().uuidString).wav")
        container.mainContext.insert(sound)
        try? container.mainContext.save()
        let url = folder.appending(path: sound.fileName)
        Task { await Self.write(buffer, to: url) }
    }

    /// Takes a sound out of the library. Pads that already play it keep their own copy.
    func remove(_ sound: LibrarySound) {
        guard let container else { return }
        try? FileManager.default.removeItem(at: folder.appending(path: sound.fileName))
        container.mainContext.delete(sound)
        try? container.mainContext.save()
    }

    func buffer(for sound: LibrarySound) -> SampleBuffer? {
        try? SampleBuffer(contentsOf: folder.appending(path: sound.fileName))
    }

    @concurrent private nonisolated static func write(_ buffer: SampleBuffer, to url: URL) async {
        try? WaveFile.encode(samples: buffer.copySamples(), sampleRate: buffer.sampleRate).write(to: url, options: .atomic)
    }
}
