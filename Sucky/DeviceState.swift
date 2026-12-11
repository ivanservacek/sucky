import AudioEngine
import DesignSystem
import Model
import Observation
import Sequencer
import Storage
import SwiftUI

/// Effects held live in FX mode. Raw values match the engine's numbering.
enum PunchKind: Int, CaseIterable {
    case stutter = 1, loopRepeat, sweep, tapeStop, dive
}

/// On the Mac a system framework also declares `Pattern`; in this app the name always means ours.
typealias Pattern = Model.Pattern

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
    var swing = 0.0
    private(set) var metronomeOn = true
    private var history = UndoStack<Project>()
    /// The punch-in effect a finger is holding right now, if any.
    private(set) var heldPunch: PunchKind?
    /// The pad the editor works on: the one touched last.
    private(set) var selectedPadIndex = 0
    private(set) var isSampling = false
    private(set) var recordingPadIndex: Int?
    private let engine = SamplerEngine()
    private let recorder = SampleRecorder()
    private var buffers: [Sample.ID: SampleBuffer] = [:]
    private var peaks: [Sample.ID: [Float]] = [:]
    private var recordingCount = 0
    private var savedFiles: Set<String> = []
    private var pendingSave: Task<Void, Never>?
    private var lastContinuousEdit: (key: String, time: Date)?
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
        engine.setTempo(project.tempo)
        engine.setMetronome(metronomeOn)
        let rendered = await Self.renderFactoryKit(sampleRate: engine.sampleRate)
        var stored: [String: SampleBuffer] = [:]
        if let saved = await Self.loadSaved() {
            project = saved.project
            stored = saved.audio
            savedFiles = Set(saved.audio.keys)
            recordingCount = project.samples.count
        }
        for sample in project.samples {
            if let buffer = rendered[sample.fileName] ?? stored[sample.fileName] {
                install(buffer, for: sample.id)
            }
        }
        syncEngine()
    }

    // MARK: Saving

    /// The single project the app keeps until documents arrive: it reopens where the user left off.
    private nonisolated static var packageURL: URL {
        URL.applicationSupportDirectory.appending(path: "Current.\(ProjectPackageLayout.fileExtension)", directoryHint: .isDirectory)
    }

    @concurrent
    private nonisolated static func loadSaved() async -> (project: Project, audio: [String: SampleBuffer])? {
        guard let loaded = try? ProjectStore.load(from: packageURL) else { return nil }
        let audio = loaded.audio.mapValues { SampleBuffer(samples: $0.samples, sampleRate: $0.sampleRate) }
        return (loaded.project, audio)
    }

    @concurrent
    private nonisolated static func write(_ project: Project, audio: [String: StoredAudio]) async -> Bool {
        (try? ProjectStore.save(project, audio: audio, to: packageURL)) != nil
    }

    /// Saves shortly after the last change, so a burst of edits writes once.
    func scheduleSave(after delay: Duration = .seconds(1)) {
        pendingSave?.cancel()
        pendingSave = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await saveNow()
        }
    }

    func saveNow() async {
        var audio: [String: StoredAudio] = [:]
        for sample in project.samples where !savedFiles.contains(sample.fileName) && !sample.fileName.hasPrefix("factory-") {
            guard let buffer = buffers[sample.id] else { continue }
            audio[sample.fileName] = StoredAudio(samples: buffer.copySamples(), sampleRate: buffer.sampleRate)
        }
        if await Self.write(project, audio: audio) {
            savedFiles.formUnion(audio.keys)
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

    // MARK: Sequencer

    var selectedPattern: Pattern {
        project.pattern(for: selectedGroup) ?? Pattern(group: selectedGroup)
    }

    /// The sixteenth-note step under the playhead, or nil when stopped or counting in.
    func playheadStep() -> Int? {
        guard let tick = engine.playheadTick, tick >= 0 else { return nil }
        let pattern = selectedPattern
        return (tick % pattern.lengthInTicks) / Pattern.ticksPerStep
    }

    /// Tempo mapped onto a knob: 60 to 200 beats per minute.
    var tempoKnob: Double {
        get { (project.tempo - 60) / 140 }
        set {
            checkpoint(continuous: "tempo")
            project.tempo = (60 + newValue * 140).rounded()
            engine.setTempo(project.tempo)
            scheduleSave()
            say(String(localized: "Tempo"), String(localized: "\(Int(project.tempo)) beats per minute"))
        }
    }

    func swingChanged() {
        sendPattern()
        turned(String(localized: "Swing"), to: swing)
    }

    func toggleMetronome() {
        metronomeOn.toggle()
        engine.setMetronome(metronomeOn)
        say(String(localized: "Metronome"), metronomeOn ? String(localized: "On") : String(localized: "Off"))
    }

    func toggleStep(_ step: Int) {
        history.record(project)
        let pad = selectedPadIndex
        project.editPattern(for: selectedGroup) { $0.toggle(step: step, pad: pad) }
        sendPattern()
        let isOn = selectedPattern.hasNote(step: step, pad: pad)
        say(String(localized: "Step \(step + 1)"), isOn ? String(localized: "On") : String(localized: "Off"))
    }

    func clearPattern() {
        history.record(project)
        project.editPattern(for: selectedGroup) { $0.notes.removeAll() }
        sendPattern()
        say(String(localized: "Group \(selectedGroup.label)"), String(localized: "Pattern cleared"))
    }

    /// Hands the current patterns to the engine. `armedSlot` marks a note the user just played
    /// by hand, so the sequencer does not play it a second time in the same pass.
    private func sendPattern(armedSlot: Int? = nil, armedTick: Int = 0) {
        var compiled = PatternCompiler.compile(project, swing: swing)
        if let armedSlot {
            let nextLoop = engine.playheadLoop + 1
            for index in compiled.events.indices where compiled.events[index].slot == armedSlot && compiled.events[index].tick >= armedTick {
                compiled.events[index].firstLoop = nextLoop
                break
            }
        }
        engine.setPattern(compiled.events, lengthInTicks: compiled.lengthInTicks)
        scheduleSave()
    }

    /// Writes a pad hit into the pattern at the nearest sixteenth.
    private func recordNote(_ pad: Pad) {
        guard let tick = engine.playheadTick, tick >= 0 else { return }
        history.record(project)
        var pattern = selectedPattern
        let local = tick % pattern.lengthInTicks
        let snapped = Quantize.snap(tick: local, length: pattern.lengthInTicks)
        pattern.add(Note(tick: snapped, pad: pad.index))
        project.editPattern(for: selectedGroup) { $0 = pattern }
        let slot = SamplerEngine.slot(group: selectedGroup, pad: pad.index)
        // A note snapped forward is still ahead of the playhead and would sound twice.
        sendPattern(armedSlot: snapped > local ? slot : nil, armedTick: tick)
    }

    /// Reloads every pad and pattern after the project changed wholesale, as undo does.
    private func syncEngine() {
        for group in project.groups {
            for pad in group.pads {
                let slot = SamplerEngine.slot(group: group.id, pad: pad.index)
                if let id = pad.sampleID, let buffer = buffers[id] {
                    engine.load(buffer, slot: slot)
                    engine.configure(slot: slot, pad: pad)
                } else {
                    engine.unload(slot: slot)
                }
            }
        }
        engine.setTempo(project.tempo)
        pushMixer()
        sendPattern()
    }

    /// Records an undo step for a continuous control once per gesture, not once per movement.
    private func checkpoint(continuous key: String) {
        let now = Date.now
        if let last = lastContinuousEdit, last.key == key, now.timeIntervalSince(last.time) < 1 {
            lastContinuousEdit = (key, now)
            return
        }
        lastContinuousEdit = (key, now)
        history.record(project)
    }

    // MARK: Mixer and effects

    private var selectedGroupIndex: Int {
        project.groups.firstIndex { $0.id == selectedGroup } ?? 0
    }

    var faderTarget: FaderTarget {
        project.groups[selectedGroupIndex].faderTarget
    }

    /// The one fader: it moves whatever the selected group has assigned to it.
    var faderValue: Double {
        get { project.groups[selectedGroupIndex][faderTarget] }
        set {
            checkpoint(continuous: "fader")
            project.groups[selectedGroupIndex][faderTarget] = newValue
            pushMixer()
            scheduleSave()
            say(String(localized: "Group \(selectedGroup.label)"), "\(faderTargetName(faderTarget)) \(newValue.formatted(.percent.precision(.fractionLength(0))))")
        }
    }

    func faderTargetName(_ target: FaderTarget) -> String {
        switch target {
        case .level: String(localized: "Level")
        case .pitch: String(localized: "Pitch")
        case .filter: String(localized: "Filter")
        case .send: String(localized: "FX send")
        }
    }

    func cycleFaderTarget() {
        let all = FaderTarget.allCases
        let next = all[((all.firstIndex(of: faderTarget) ?? 0) + 1) % all.count]
        history.record(project)
        project.groups[selectedGroupIndex].faderTarget = next
        scheduleSave()
        say(String(localized: "Fader moves"), faderTargetName(next))
    }

    func sendEffectName(_ kind: SendEffectKind) -> String {
        switch kind {
        case .delay: String(localized: "Delay")
        case .reverb: String(localized: "Reverb")
        case .drive: String(localized: "Drive")
        case .chorus: String(localized: "Chorus")
        }
    }

    func select(_ kind: SendEffectKind) {
        history.record(project)
        project.sendEffect = kind
        pushMixer()
        scheduleSave()
        say(String(localized: "Send effect"), sendEffectName(kind))
    }

    func toggleDucking() {
        history.record(project)
        project.ducking.toggle()
        pushMixer()
        scheduleSave()
        say(String(localized: "Duck"), project.ducking ? String(localized: "Group A pushes the others down") : String(localized: "Off"))
    }

    func toggleCompressor() {
        history.record(project)
        project.compressor.toggle()
        pushMixer()
        scheduleSave()
        say(String(localized: "Squash"), project.compressor ? String(localized: "On") : String(localized: "Off"))
    }

    func punchName(_ kind: PunchKind) -> String {
        switch kind {
        case .stutter: String(localized: "Stutter")
        case .loopRepeat: String(localized: "Repeat")
        case .sweep: String(localized: "Sweep")
        case .tapeStop: String(localized: "Tape stop")
        case .dive: String(localized: "Dive")
        }
    }

    func holdPunch(_ kind: PunchKind) {
        heldPunch = kind
        engine.setPunch(kind.rawValue)
        say(punchName(kind), String(localized: "Let go to stop"))
    }

    func releasePunch(_ kind: PunchKind) {
        guard heldPunch == kind else { return }
        heldPunch = nil
        engine.setPunch(nil)
        say(punchName(kind), String(localized: "Off"))
    }

    private func pushMixer() {
        for (index, group) in project.groups.enumerated() {
            engine.setGroup(index, level: group.level, pitchRatio: group.pitchRatio, filter: group.filter, send: group.send)
        }
        engine.setSendEffect(SendEffectKind.allCases.firstIndex(of: project.sendEffect) ?? 0)
        engine.setDucking(project.ducking)
        engine.setCompressor(project.compressor)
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
        if isRecording { recordNote(pad) }
        say(String(localized: "Pad \(pad.index + 1)"), name(of: pad) ?? "")
    }

    /// Keys mode: plays the selected pad's sound `semitones` above its own pitch.
    func pressKey(_ semitones: Int) {
        guard let pad = selectedPad, !pad.isEmpty else {
            say(String(localized: "Keys"), String(localized: "Tap a pad with a sound first"))
            return
        }
        engine.trigger(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index), pitchRatio: pow(2, Double(semitones) / 12))
        say(name(of: pad) ?? "", String(localized: "\(semitones) semitones up"))
    }

    func releaseKey() {
        guard let pad = selectedPad else { return }
        engine.release(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index))
    }

    func release(_ pad: Pad) {
        if recordingPadIndex == pad.index {
            finishRecording(into: pad)
        } else {
            engine.release(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index))
        }
    }

    /// Changes the selected pad and pushes its settings to the engine.
    func editSelectedPad(_ title: String, _ value: String, undoable: Bool = false, _ change: (inout Pad) -> Void) {
        if undoable { history.record(project) } else { checkpoint(continuous: title) }
        guard let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup }),
              let padIndex = project.groups[groupIndex].pads.firstIndex(where: { $0.index == selectedPadIndex })
        else { return }
        change(&project.groups[groupIndex].pads[padIndex])
        let pad = project.groups[groupIndex].pads[padIndex]
        engine.configure(slot: SamplerEngine.slot(group: selectedGroup, pad: pad.index), pad: pad)
        scheduleSave()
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
        history.record(project)
        let sample = Sample(name: name, fileName: "\(UUID().uuidString).wav")
        project.samples.append(sample)
        project.groups[groupIndex].pads[padIndex] = Pad(index: index, sampleID: sample.id)
        install(buffer, for: sample.id)
        let slot = SamplerEngine.slot(group: selectedGroup, pad: index)
        engine.load(buffer, slot: slot)
        engine.configure(slot: slot, pad: project.groups[groupIndex].pads[padIndex])
        engine.trigger(slot: slot)
        scheduleSave()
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
        case .keys: say(String(localized: "Keys"), String(localized: "The last pad plays as notes"))
        case .fx: say(String(localized: "FX"), String(localized: "Hold a key for an effect"))
        }
    }

    func togglePlay() {
        if isPlaying {
            engine.stop()
            isPlaying = false
            isRecording = false
            say(String(localized: "Play"), String(localized: "Stopped"))
        } else {
            sendPattern()
            engine.play(fromTick: 0)
            isPlaying = true
            say(String(localized: "Play"), String(localized: "Playing"))
        }
    }

    func toggleRecord() {
        if isRecording {
            isRecording = false
            say(String(localized: "Record"), String(localized: "Off. Still playing"))
            return
        }
        isRecording = true
        if isPlaying {
            say(String(localized: "Record"), String(localized: "Tap pads to add them"))
        } else {
            // Forgiving by default: one bar of count-in, then the loop starts.
            sendPattern()
            engine.play(fromTick: -Pattern.ticksPerBar)
            isPlaying = true
            say(String(localized: "Record"), String(localized: "Four clicks, then tap pads"))
        }
    }

    func sample() {
        isSampling.toggle()
        say(String(localized: "Sample"), isSampling ? String(localized: "Hold a pad to record into it") : String(localized: "Off"))
    }

    func undo() {
        guard let previous = history.undo(current: project) else {
            say(String(localized: "Undo"), String(localized: "Nothing to undo"))
            return
        }
        project = previous
        syncEngine()
        say(String(localized: "Undo"), String(localized: "Done"))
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
