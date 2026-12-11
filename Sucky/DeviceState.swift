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
    var level = 0.8
    var tone = 1.0
    var fader = 0.7
    private let engine = SamplerEngine()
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
            isRecording: isRecording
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
        let buffers = await Self.renderFactoryKit(sampleRate: engine.sampleRate)
        for group in project.groups {
            for pad in group.pads {
                guard let fileName = project.sample(pad.sampleID)?.fileName, let buffer = buffers[fileName] else { continue }
                engine.load(buffer, slot: SamplerEngine.slot(group: group.id, pad: pad.index))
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

    func press(_ pad: Pad) {
        if !pad.isEmpty {
            engine.trigger(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index))
        }
        say(
            String(localized: "Pad \(pad.index + 1)"),
            name(of: pad) ?? String(localized: "Hold to record")
        )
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
        say(String(localized: "Sample"), String(localized: "Hold a pad to record into it"))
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
