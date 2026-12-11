import AudioEngine
import DesignSystem
import Model
import Observation
import SwiftUI

/// Everything the main surface shows. Views hold no state of their own,
/// so swapping layouts when the display folds loses nothing.
@Observable
final class DeviceState {
    enum Mode: String, CaseIterable {
        case pads, keys, fx
    }

    var project = FactoryKit.project(name: String(localized: "First Beat"))
    var colorway: Colorway = .standard
    var selectedGroup: GroupID = .a
    var mode: Mode = .pads
    var isPlaying = false
    var isRecording = false
    var showsMore = false
    var showsImporter = false
    private(set) var isRecordingSample = false
    var level = 0.8
    var tone = 1.0
    var fader = 0.7
    /// The pad the editor works on: the one touched last.
    private(set) var selectedPadIndex = 0
    private(set) var isSampling = false
    private(set) var recordingPadIndex: Int?
    private let engine = SamplerEngine()
    private let recorder = SampleRecorder()
    private var buffers: [Sample.ID: SampleBuffer] = [:]
    private var peaks: [Sample.ID: [Float]] = [:]
    private var recordingCount = 0
    private(set) var touchedTitle = String(localized: "Ready")
    private(set) var touchedValue = String(localized: "Tap any pad")

    var isAmbient: Bool { colorway == .darkAmbient }

    var pads: [Pad] { project.group(selectedGroup)?.pads ?? [] }

    var readout: DisplayReadout {
        DisplayReadout(
            numeral: String(Int(project.tempo.rounded())),
            numeralCaption: String(localized: "BPM"),
            title: touchedTitle,
            value: touchedValue,
            isPlaying: isPlaying,
            isRecording: isRecording || isRecordingSample
        )
    }

    func name(of pad: Pad) -> String? {
        project.sample(pad.sampleID)?.name
    }

    func say(_ title: String, _ value: String) {
        touchedTitle = title
        touchedValue = value
    }

    /// Starts the audio graph and loads the factory sounds. Safe to call more than once.
    func startAudio() async {
        guard !engine.isRunning else { return }
        do {
            try engine.start()
        } catch {
            say(String(localized: "Audio"), String(localized: "Could not start sound"))
            return
        }
        engine.setMasterLevel(level)
        engine.setTone(tone)
        let rendered = await Self.renderFactoryKit(sampleRate: engine.sampleRate)
        for group in project.groups {
            for pad in group.pads {
                guard let sample = project.sample(pad.sampleID), let buffer = rendered[sample.fileName] else { continue }
                install(buffer, for: sample.id)
                engine.load(buffer, slot: SamplerEngine.slot(group: group.id, pad: pad.index))
                engine.configure(slot: SamplerEngine.slot(group: group.id, pad: pad.index), pad: pad)
            }
        }
    }

    /// Synthesizes the kit away from the main actor so launch stays responsive.
    @concurrent
    private nonisolated static func renderFactoryKit(sampleRate: Double) async -> [String: SampleBuffer] {
        var buffers: [String: SampleBuffer] = [:]
        for voice in FactoryKit.Voice.allCases {
            buffers[voice.fileName] = SampleBuffer(samples: FactorySynth.render(voice, sampleRate: sampleRate), sampleRate: sampleRate)
        }
        return buffers
    }

    func levelChanged() {
        engine.setMasterLevel(level)
        turned(String(localized: "Level"), to: level)
    }

    func toneChanged() {
        engine.setTone(tone)
        turned(String(localized: "Tone"), to: tone)
    }

    // MARK: Pads

    var selectedPad: Pad? {
        pads.first { $0.index == selectedPadIndex }
    }

    var selectedPeaks: [Float] {
        selectedPad?.sampleID.flatMap { peaks[$0] } ?? []
    }

    func press(_ pad: Pad) {
        selectedPadIndex = pad.index
        if pad.isEmpty || isSampling {
            beginRecording(into: pad)
            return
        }
        engine.trigger(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index))
        say(String(localized: "Pad \(pad.index + 1)"), name(of: pad) ?? "")
    }

    func release(_ pad: Pad) {
        if recordingPadIndex == pad.index {
            finishRecording(into: pad)
        } else {
            engine.release(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index))
        }
    }

    /// Changes the selected pad and pushes its settings to the engine.
    func editSelectedPad(_ title: String, _ value: String, _ change: (inout Pad) -> Void) {
        guard let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup }),
              let padIndex = project.groups[groupIndex].pads.firstIndex(where: { $0.index == selectedPadIndex })
        else { return }
        change(&project.groups[groupIndex].pads[padIndex])
        let pad = project.groups[groupIndex].pads[padIndex]
        engine.configure(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index), pad: pad)
        say(title, value)
    }

    // MARK: Sampling

    private func install(_ buffer: SampleBuffer, for id: Sample.ID) {
        buffers[id] = buffer
        peaks[id] = buffer.peaks(count: 96)
    }

    /// Puts new audio on a pad, replacing whatever was there.
    private func assign(_ buffer: SampleBuffer, named name: String, toPad index: Int) {
        guard let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup }),
              let padIndex = project.groups[groupIndex].pads.firstIndex(where: { $0.index == index })
        else { return }
        let sample = Sample(name: name, fileName: "\(UUID().uuidString).wav")
        project.samples.append(sample)
        project.groups[groupIndex].pads[padIndex] = Pad(index: index, sampleID: sample.id)
        install(buffer, for: sample.id)
        let slot = SamplerEngine.slot(group: selectedGroup, pad: index)
        engine.load(buffer, slot: slot)
        engine.configure(slot: slot, pad: project.groups[groupIndex].pads[padIndex])
        engine.trigger(slot: slot)
    }

    private func beginRecording(into pad: Pad) {
        recordingPadIndex = pad.index
        say(String(localized: "Pad \(pad.index + 1)"), String(localized: "Keep holding and make a sound"))
        Task {
            guard await recorder.requestPermission() else {
                recordingPadIndex = nil
                say(String(localized: "Microphone"), String(localized: "Allow it in Settings to record"))
                return
            }
            // The finger may have lifted while the permission prompt was up.
            guard recordingPadIndex == pad.index else { return }
            do {
                try recorder.start()
                isRecordingSample = true
            } catch {
                recordingPadIndex = nil
                say(String(localized: "Microphone"), String(localized: "No sound input found"))
            }
        }
    }

    private func finishRecording(into pad: Pad) {
        recordingPadIndex = nil
        isRecordingSample = false
        guard let buffer = recorder.stop() else {
            say(String(localized: "Pad \(pad.index + 1)"), String(localized: "Too short. Hold the pad longer"))
            return
        }
        isSampling = false
        recordingCount += 1
        let name = String(localized: "Rec \(recordingCount)")
        assign(buffer, named: name, toPad: pad.index)
        say(String(localized: "Pad \(pad.index + 1)"), String(localized: "Recorded"))
    }

    /// Loads an audio file onto the selected pad.
    func importSample(from url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let buffer = try SampleBuffer(contentsOf: url)
            assign(buffer, named: url.deletingPathExtension().lastPathComponent, toPad: selectedPadIndex)
            say(String(localized: "Pad \(selectedPadIndex + 1)"), String(localized: "Imported"))
        } catch {
            say(String(localized: "Import"), String(localized: "Could not read that file"))
        }
    }

    func select(_ group: GroupID) {
        selectedGroup = group
        say(String(localized: "Group \(group.label)"), String(localized: "Selected"))
    }

    func select(_ mode: Mode) {
        self.mode = mode
        switch mode {
        case .pads: say(String(localized: "Pads"), String(localized: "One sound per pad"))
        case .keys: say(String(localized: "Keys"), String(localized: "Play one sound as notes"))
        case .fx: say(String(localized: "FX"), String(localized: "Hold a pad for an effect"))
        }
    }

    func togglePlay() {
        isPlaying.toggle()
        if !isPlaying { isRecording = false }
        say(String(localized: "Play"), isPlaying ? String(localized: "Playing") : String(localized: "Stopped"))
    }

    func toggleRecord() {
        isRecording.toggle()
        if isRecording { isPlaying = true }
        say(
            String(localized: "Record"),
            isRecording ? String(localized: "Press record and tap pads") : String(localized: "Stopped")
        )
    }

    func sample() {
        isSampling.toggle()
        say(String(localized: "Sample"), isSampling ? String(localized: "Hold a pad to record into it") : String(localized: "Off"))
    }

    func undo() {
        say(String(localized: "Undo"), String(localized: "Nothing to undo"))
    }

    func toggleAmbient() {
        colorway = isAmbient ? .standard : .darkAmbient
        say(String(localized: "Ambient"), isAmbient ? String(localized: "On") : String(localized: "Off"))
    }

    func toggleMore() {
        showsMore.toggle()
        say(String(localized: "More"), showsMore ? String(localized: "Open") : String(localized: "Closed"))
    }

    func turned(_ title: String, to value: Double) {
        say(title, value.formatted(.percent.precision(.fractionLength(0))))
    }
}
