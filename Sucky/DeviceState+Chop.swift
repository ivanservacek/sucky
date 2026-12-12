import AudioEngine
import Foundation
import Model
import Sequencer

/// Cutting one sound across the pads and fitting a sound to the tempo.
extension DeviceState {
    /// Cuts the selected pad's sound across the pads of the group: at its hits when it has
    /// clear ones, such as a drum loop, and into twelve equal pieces when it does not.
    func sliceAcrossPads() {
        guard let source = selectedPad, let id = source.sampleID, let buffer = buffers[id],
              let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup })
        else {
            say(String(localized: "Slice"), String(localized: "This pad is empty"))
            return
        }
        history.record(project)
        let count = project.groups[groupIndex].pads.count
        let hits = Onsets.find(in: buffer.copySamples(), sampleRate: buffer.sampleRate, limit: count)
        // Fewer than four hits is not a loop worth cutting by ear; equal pieces serve better.
        let cutsAtHits = hits.count >= 4
        let starts = cutsAtHits ? hits : (0..<count).map { Double($0) / Double(count) }
        for (position, start) in starts.enumerated() where position < count {
            let index = project.groups[groupIndex].pads[position].index
            project.groups[groupIndex].pads[position] = Pad(
                index: index,
                sampleID: id,
                trimStart: start,
                trimEnd: position + 1 < starts.count ? starts[position + 1] : 1
            )
        }
        syncEngine()
        scheduleSave()
        say(
            cutsAtHits ? String(localized: "Cut at \(starts.count) hits") : String(localized: "Cut into \(starts.count) equal pieces"),
            String(localized: "Undo brings the old sounds back")
        )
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
