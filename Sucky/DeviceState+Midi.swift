import AudioEngine
import Foundation
import Model

/// MIDI in: notes play pads, transport messages start and stop, taught knobs move controls.
extension DeviceState {
    /// The lowest note that plays a pad. Group A starts here, then B, C and D, twelve notes each.
    static let firstPadNote = 36
    private static let controlMapKey = "midiControlMap"

    /// Listens for MIDI until the task is cancelled. Does nothing where MIDI is unavailable.
    func startMidi() async {
        guard midi == nil, let input = MidiInput(name: "Sucky") else { return }
        midi = input
        let saved = UserDefaults.standard.dictionary(forKey: Self.controlMapKey) as? [String: String] ?? [:]
        for (number, name) in saved {
            if let number = Int(number), let target = LearnTarget(rawValue: name) {
                controlMap[number] = target
            }
        }
        midiSourceCount = input.connectAllSources()
        for await message in input.messages {
            handle(message)
        }
    }

    private func handle(_ message: MidiMessage) {
        switch message {
        case .noteOn(let note, let velocity):
            guard let (group, pad) = pad(forNote: note), !pad.isEmpty else { return }
            let strength = Double(velocity) / 127
            engine.trigger(slot: SamplerEngine.slot(group: group, pad: pad.index), velocity: Float(strength))
            if isRecording, group == selectedGroup { recordNote(pad, velocity: strength) }
            say(String(localized: "Pad \(pad.index + 1)"), name(of: pad) ?? "")
        case .noteOff(let note):
            guard let (group, pad) = pad(forNote: note) else { return }
            engine.release(slot: SamplerEngine.slot(group: group, pad: pad.index))
        case .control(let number, let value):
            turnControl(number, to: Double(value) / 127)
        case .start:
            if !isPlaying { togglePlay() }
        case .stop:
            if isPlaying { togglePlay() }
        case .clock(let seconds):
            followClock(seconds)
        case .setupChanged:
            midiSourceCount = midi?.connectAllSources() ?? 0
        }
    }

    /// Matches the tempo to a sequencer that sends MIDI clock. The transport follows
    /// its start and stop messages; the tempo follows its pulses, checked once a beat.
    private func followClock(_ seconds: Double) {
        guard let measured = clock.pulse(at: seconds) else { return }
        let tempo = min(200, max(60, measured.rounded()))
        // A pulse or two of jitter must not make the tempo flicker.
        guard abs(measured - project.tempo) >= 0.75, tempo != project.tempo else { return }
        project.tempo = tempo
        engine.setTempo(tempo)
        scheduleSave()
        say(String(localized: "Tempo from MIDI clock"), String(localized: "\(Int(tempo)) beats per minute"))
    }

    private func pad(forNote note: Int) -> (GroupID, Pad)? {
        let index = note - Self.firstPadNote
        let groups = GroupID.allCases
        guard index >= 0, index < groups.count * PadGroup.padCount else { return nil }
        let group = groups[index / PadGroup.padCount]
        guard let pads = project.group(group)?.pads, pads.indices.contains(index % PadGroup.padCount) else { return nil }
        return (group, pads[index % PadGroup.padCount])
    }

    private func turnControl(_ number: Int, to value: Double) {
        if isLearning, let target = learnTarget {
            // One MIDI knob per control: teaching a new one replaces the old one.
            controlMap = controlMap.filter { $0.value != target }
            controlMap[number] = target
            saveControlMap()
            isLearning = false
            learnTarget = nil
            say(learnName(target), String(localized: "Follows MIDI knob \(number)"))
            return
        }
        guard let target = controlMap[number] else { return }
        switch target {
        case .level: level = value
        case .tempo: tempoKnob = value
        case .fader: faderValue = value
        case .swing:
            swing = value
            swingChanged()
        }
    }

    /// Called when an on-screen control moves, so LEARN knows which one the user means.
    func touched(_ target: LearnTarget) {
        guard isLearning else { return }
        learnTarget = target
        say(learnName(target), String(localized: "Now move a MIDI knob"))
    }

    func learnName(_ target: LearnTarget) -> String {
        switch target {
        case .level: String(localized: "Level")
        case .tempo: String(localized: "Tempo")
        case .fader: String(localized: "Fader")
        case .swing: String(localized: "Swing")
        }
    }

    func toggleLearn() {
        isLearning.toggle()
        learnTarget = nil
        say(String(localized: "Learn"), isLearning ? String(localized: "Turn a knob on screen") : String(localized: "Off"))
    }

    func forgetControls() {
        controlMap.removeAll()
        saveControlMap()
        isLearning = false
        say(String(localized: "MIDI"), String(localized: "All knobs forgotten"))
    }

    private func saveControlMap() {
        var stored: [String: String] = [:]
        for (number, target) in controlMap {
            stored[String(number)] = target.rawValue
        }
        UserDefaults.standard.set(stored, forKey: Self.controlMapKey)
    }
}
