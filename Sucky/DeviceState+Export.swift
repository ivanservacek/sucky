import AudioEngine
import Foundation
import Model
import Sequencer
import Storage

/// Export: one pass of the loop, rendered faster than real time into a sound file.
extension DeviceState {
    /// Tracks of different lengths can take very long to line up; the file stops here.
    private static let maximumExportBars = 16
    private nonisolated static let exportSampleRate = 48_000.0

    func exportLoop() {
        guard !isExporting else { return }
        let hasNotes = project.patterns.contains { !$0.notes.isEmpty }
        guard hasNotes || isAmbient else {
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
