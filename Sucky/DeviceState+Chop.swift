import AudioEngine
import Foundation
import Model
import Sequencer

/// Cutting one sound across the pads and fitting a sound to the tempo.
extension DeviceState {
    /// Spreads the selected pad's sound over all twelve pads of the group, one piece each.
    func sliceAcrossPads() {
        guard let source = selectedPad, let id = source.sampleID,
              let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup })
        else {
            say(String(localized: "Slice"), String(localized: "This pad is empty"))
            return
        }
        history.record(project)
        let count = project.groups[groupIndex].pads.count
        for position in project.groups[groupIndex].pads.indices {
            let index = project.groups[groupIndex].pads[position].index
            project.groups[groupIndex].pads[position] = Pad(
                index: index,
                sampleID: id,
                trimStart: Double(position) / Double(count),
                trimEnd: Double(position + 1) / Double(count)
            )
        }
        syncEngine()
        scheduleSave()
        say(String(localized: "Sliced into \(count) pads"), String(localized: "Undo brings the old sounds back"))
    }

    /// Stretches the selected pad's sound to a whole number of beats, keeping its pitch.
    func fitToTempo() {
        guard !isStretching else { return }
        guard let pad = selectedPad, let id = pad.sampleID, let buffer = buffers[id] else {
            say(String(localized: "Fit"), String(localized: "This pad is empty"))
            return
        }
        let seconds = Double(buffer.frameCount) / buffer.sampleRate
        let fit = TimeStretch.fit(seconds: seconds, tempo: project.tempo)
        guard abs(fit.ratio - 1) > 0.005 else {
            say(String(localized: "Fit"), String(localized: "Already \(fit.beats) beats long"))
            return
        }
        guard TimeStretch.ratioRange.contains(fit.ratio) else {
            say(String(localized: "Fit"), String(localized: "Too far from the tempo"))
            return
        }
        isStretching = true
        say(String(localized: "Fit"), String(localized: "Working"))
        let name = name(of: pad) ?? String(localized: "Sound")
        let group = selectedGroup
        Task {
            let stretched = await Self.stretch(buffer, ratio: fit.ratio)
            isStretching = false
            // The user may have moved on while the sound was being worked on.
            guard selectedGroup == group, selectedPad?.sampleID == id else { return }
            assign(stretched, named: name, toPad: pad.index, keeping: pad)
            say(String(localized: "Fit"), String(localized: "Now \(fit.beats) beats at this tempo"))
        }
    }

    @concurrent private nonisolated static func stretch(_ buffer: SampleBuffer, ratio: Double) async -> SampleBuffer {
        SampleBuffer(samples: TimeStretch.stretch(buffer.copySamples(), ratio: ratio), sampleRate: buffer.sampleRate)
    }
}
