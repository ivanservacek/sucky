import AudioEngine
import Foundation
import Model
import Sequencer
import Storage
import CoreTransferable
import UniformTypeIdentifiers

/// Export: one pass of the loop, rendered faster than real time into a sound file.
extension DeviceState {
    /// Tracks of different lengths can take very long to line up; the file stops here.
    private static let maximumExportBars = 16
    private nonisolated static let exportSampleRate = 48_000.0

    func exportLoop() {
        guard !isExporting else { return }
        guard hasLoop else {
            say(String(localized: "Export"), String(localized: "Record a beat first"))
            return
        }
        isExporting = true
        say(String(localized: "Export"), String(localized: "Rendering the loop"))
        Task {
            let url = await renderLoopToFile()
            isExporting = false
            guard let url else {
                say(String(localized: "Export"), String(localized: "Could not write the file"))
                return
            }
            exportURL = url
            showsExporter = true
        }
    }

    func exportFinished(saved: Bool) {
        // A saved file was moved to where the user chose; a cancelled one is still in the way.
        if !saved, let url = exportURL {
            try? FileManager.default.removeItem(at: url)
        }
        exportURL = nil
        say(String(localized: "Export"), saved ? String(localized: "Saved") : String(localized: "Cancelled"))
    }

    /// Whether there is anything to hear: a beat in some pattern, or the ambient layers.
    var hasLoop: Bool {
        isAmbient || project.patterns.contains { !$0.notes.isEmpty }
    }

    /// Renders the loop for the share sheet, which asks for the file only once the user
    /// has picked where it goes.
    func renderLoopForSharing() async -> URL? {
        guard hasLoop else {
            say(String(localized: "Share"), String(localized: "Record a beat first"))
            return nil
        }
        say(String(localized: "Share"), String(localized: "Rendering the loop"))
        let url = await renderLoopToFile()
        say(String(localized: "Share"), url == nil ? String(localized: "Could not write the file") : String(localized: "Ready"))
        return url
    }

    private func renderLoopToFile() async -> URL? {
        // A second engine with the same sounds and settings, so the live one keeps playing.
        let offline = SamplerEngine(offlineSampleRate: Self.exportSampleRate)
        syncEngine(offline)
        offline.setMasterLevel(level)
        offline.setMetronome(false)
        if isAmbient { offline.setAmbientMaster(1, fadeSeconds: 0.5) }
        offline.play(fromTick: 0)
        let loopTicks = PatternCompiler.compile(project, swing: swing).lengthInTicks
        let ticks = min(loopTicks, Self.maximumExportBars * Pattern.ticksPerBar)
        let seconds = Double(ticks) / Double(Pattern.ticksPerBeat) * 60 / project.tempo
        let audio = await offline.renderOffline(frames: Int(seconds * Self.exportSampleRate))
        return await Self.writeExport(left: audio.left, right: audio.right, name: project.name)
    }

    @concurrent
    private nonisolated static func writeExport(left: [Float], right: [Float], name: String) async -> URL? {
        let data = WaveFile.encodeStereo16(left: left, right: right, sampleRate: exportSampleRate)
        let safeName = name.isEmpty ? "Sucky" : name.replacing("/", with: "-")
        let url = FileManager.default.temporaryDirectory.appending(path: "\(safeName).wav")
        do {
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            return nil
        }
    }
}

/// The loop as a sound file, made at the moment the share sheet needs it.
struct SharedLoop: Transferable {
    let state: DeviceState

    enum Failure: Error {
        case nothingToShare
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .wav) { loop in
            guard let url = await loop.state.renderLoopForSharing() else { throw Failure.nothingToShare }
            return SentTransferredFile(url)
        }
    }
}
