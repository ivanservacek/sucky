import AudioEngine
import DesignSystem
import Model
import Remote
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

    /// What the MORE key shows; each press moves to the next page, then closes.
    enum MorePage {
        case menu, sound, steps, track, song, midi, files
    }

    /// On-screen controls a MIDI knob can be taught to move.
    enum LearnTarget: String, CaseIterable {
        case level, tempo, fader, swing
    }

    var project = FactoryKit.project(name: String(localized: "First Beat"))
    var colorway: Colorway = .standard
    var selectedGroup: GroupID = .a
    var mode: Mode = .pads
    var isPlaying = false
    var isRecording = false
    var showsMore = false
    private(set) var morePage: MorePage = .menu
    /// The step the lock knobs work on: the one touched last.
    var selectedStep = 0
    /// Which bar of the pattern the sixteen step keys show.
    var stepPage = 0
    private var tapTimes: [Date] = []
    /// How far the SHIFT knob has moved the selected track.
    private var trackShift = 0
    var showsImporter = false
    var showsExporter = false
    /// The rendered loop waiting in the temporary folder for the user to pick a place for it.
    var exportURL: URL?
    var isExporting = false
    private(set) var isRecordingSample = false
    var level = 0.8
    var swing = 0.0
    private(set) var metronomeOn = true
    var history = UndoStack<Project>()
    /// The punch-in effect a finger is holding right now, if any.
    private(set) var heldPunch: PunchKind?
    /// The pad the editor works on: the one touched last.
    private(set) var selectedPadIndex = 0
    private(set) var isSampling = false
    private(set) var recordingPadIndex: Int?
    let engine = SamplerEngine()
    /// The connection to the watch app, where there is one.
    var remote: RemoteLink?
    /// Where the projects live, once it is known whether iCloud Drive is available.
    var library: ProjectLibrary?
    var isCloudLibrary = false
    /// The package the open project saves into.
    var currentPackage: URL?
    var projectNames: [String] = []
    /// DELETE was tapped once and waits for the second tap.
    var deleteArmed = false
    /// The synthesized kit, kept so a new or reopened project gets its sounds at once.
    var factoryBuffers: [String: SampleBuffer] = [:]
    /// Every sound ever recorded or imported, kept across projects. Opened on first use.
    @ObservationIgnored lazy var sounds = SoundLibrary()
    /// Where SOUND + and SOUND - last stopped in the list of sounds.
    var browsePosition: Int?
    /// FORGET was tapped once on a library sound; the next tap removes it.
    var forgetArmed = false
    /// A sound is being fitted to the tempo in the background.
    var isStretching = false
    var midi: MidiInput?
    /// CLOCK is lit: other gear gets start, stop and tempo from this device.
    var sendsClock = UserDefaults.standard.bool(forKey: "midiSendsClock")
    @ObservationIgnored var midiOutput: MidiOutput?
    @ObservationIgnored var clockTask: Task<Void, Never>?
    /// Fed many times a second; nothing on screen reads it.
    @ObservationIgnored var clock = ClockFollower()
    var midiSourceCount = 0
    /// LEARN is lit: the next on-screen knob touched and the next MIDI knob moved get tied together.
    var isLearning = false
    var learnTarget: LearnTarget?
    /// MIDI controller number to the control it moves.
    var controlMap: [Int: LearnTarget] = [:]
    private let recorder = SampleRecorder()
    var buffers: [Sample.ID: SampleBuffer] = [:]
    var peaks: [Sample.ID: [Float]] = [:]
    var recordingCount = 0
    var savedFiles: Set<String> = []
    /// Sound files already copied to the container the plug-in reads.
    var publishedFiles: Set<String> = []
    var pendingSave: Task<Void, Never>?
    private var lastContinuousEdit: (key: String, time: Date)?
    /// The layer waiting for a pad to be frozen into it.
    private(set) var armedLayer: Int?
    /// Minutes until ambient fades out, or nil when no sleep timer is set.
    private(set) var sleepMinutes: Int?
    private(set) var isResampling = false
    private var isAsleep = false
    private var sleepTask: Task<Void, Never>?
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
        factoryBuffers = await Self.renderFactoryKit(sampleRate: engine.sampleRate)
        await openLibrary()
    }

    // MARK: Saving

    @concurrent
    nonisolated static func loadSaved(from package: URL) async -> (project: Project, audio: [String: SampleBuffer])? {
        guard let loaded = try? ProjectStore.coordinatedLoad(from: package) else { return nil }
        let audio = loaded.audio.mapValues { SampleBuffer(samples: $0.samples, sampleRate: $0.sampleRate) }
        return (loaded.project, audio)
    }

    /// Writes the project, then clears out sample files nothing refers to any more.
    /// Returns the removed file names, or nil when the write failed.
    @concurrent
    private nonisolated static func write(_ project: Project, audio: [String: StoredAudio], to package: URL) async -> [String]? {
        guard (try? ProjectStore.coordinatedSave(project, audio: audio, to: package)) != nil else { return nil }
        return ProjectLibrary.removeOrphans(in: package, keeping: Set(project.samples.map(\.fileName)))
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
        guard let package = currentPackage else { return }
        var audio: [String: StoredAudio] = [:]
        for sample in project.withoutUnusedSamples().samples where !savedFiles.contains(sample.fileName) && !sample.fileName.hasPrefix("factory-") {
            guard let buffer = buffers[sample.id] else { continue }
            audio[sample.fileName] = StoredAudio(samples: buffer.copySamples(), sampleRate: buffer.sampleRate)
        }
        if let removed = await Self.write(project.withoutUnusedSamples(), audio: audio, to: package) {
            savedFiles.formUnion(audio.keys)
            // Undo may bring a removed sound back; it then has to be written again.
            savedFiles.subtract(removed)
        }
        await publishKit()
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
        touched(.level)
    }

    // MARK: Sequencer

    var selectedPattern: Pattern {
        project.pattern(for: selectedGroup) ?? Pattern(group: selectedGroup)
    }

    /// The sixteenth-note step under the playhead, or nil when stopped or counting in.
    func playheadStep() -> Int? {
        guard let tick = engine.playheadTick, tick >= 0 else { return nil }
        return (tick % (selectedTrackSteps * Pattern.ticksPerStep)) / Pattern.ticksPerStep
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
            touched(.tempo)
        }
    }

    func swingChanged() {
        sendPattern()
        turned(String(localized: "Swing"), to: swing)
        touched(.swing)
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
        selectedStep = step
        say(String(localized: "Step \(step + 1)"), isOn ? String(localized: "On") : String(localized: "Off"))
    }

    // MARK: Step locks and tracks

    /// How many steps the selected pad's track runs before it starts over.
    var selectedTrackSteps: Int {
        selectedPattern.steps(forPad: selectedPadIndex)
    }

    private var selectedNote: Note? {
        selectedPattern.note(step: selectedStep, pad: selectedPadIndex)
    }

    /// Moves the lock knobs to a neighboring step without switching anything on or off.
    func moveStep(by offset: Int) {
        let count = selectedTrackSteps
        selectedStep = (((selectedStep + offset) % count) + count) % count
        stepPage = selectedStep / 16
        say(String(localized: "Step \(selectedStep + 1)"), selectedNote == nil ? String(localized: "Off") : String(localized: "On"))
    }

    /// Changes the selected step. Turning a knob on a step that is off switches it on.
    private func editStep(_ key: String, _ value: String, _ change: (inout Note) -> Void) {
        checkpoint(continuous: "step-\(key)")
        let step = min(selectedStep, selectedTrackSteps - 1)
        let pad = selectedPadIndex
        selectedStep = step
        project.editPattern(for: selectedGroup) { $0.editNote(step: step, pad: pad, change) }
        sendPattern()
        say(String(localized: "Step \(step + 1)"), value)
    }

    var stepChance: Double {
        get { selectedNote?.probability ?? 1 }
        set {
            editStep("chance", String(localized: "Chance \(Int((newValue * 100).rounded())) percent")) { $0.probability = newValue }
        }
    }

    /// One to four hits inside the step.
    var stepRepeat: Double {
        get { Double((selectedNote?.ratchet ?? 1) - 1) / 3 }
        set {
            let count = 1 + Int((newValue * 3).rounded())
            guard count != selectedNote?.ratchet else { return }
            editStep("repeat", String(localized: "Plays \(count) times")) { $0.ratchet = count }
        }
    }

    /// An octave down to an octave up, for this step only.
    var stepPitch: Double {
        get { Double((selectedNote?.pitch ?? 0) + 12) / 24 }
        set {
            let semitones = Int((newValue * 24).rounded()) - 12
            guard semitones != selectedNote?.pitch else { return }
            editStep("pitch", String(localized: "Pitch \(semitones) semitones")) { $0.pitch = semitones }
        }
    }

    var stepLoudness: Double {
        get { selectedNote?.velocity ?? 1 }
        set {
            let velocity = max(0.05, newValue)
            editStep("loud", String(localized: "Loudness \(Int((velocity * 100).rounded())) percent")) { $0.velocity = velocity }
        }
    }

    /// Plays the step a little late, up to half a step, for a looser feel.
    var stepNudge: Double {
        get { Double((selectedNote?.tick ?? 0) % Pattern.ticksPerStep) / Double(Pattern.nudgeRange.upperBound) }
        set {
            let late = Int((newValue * Double(Pattern.nudgeRange.upperBound)).rounded())
            guard late != (selectedNote?.tick ?? -1) % Pattern.ticksPerStep else { return }
            let percent = late * 100 / Pattern.ticksPerStep
            let value = late == 0 ? String(localized: "On the grid") : String(localized: "Late by \(percent) percent of a step")
            editStep("nudge", value) { $0.tick = $0.tick / Pattern.ticksPerStep * Pattern.ticksPerStep + late }
        }
    }

    // MARK: Tempo by tapping, pattern length

    /// Sets the tempo from the pace of the last few taps.
    func tapTempo() {
        let now = Date.now
        if let last = tapTimes.last, now.timeIntervalSince(last) > 2 {
            tapTimes.removeAll()
        }
        tapTimes.append(now)
        if tapTimes.count > 4 {
            tapTimes.removeFirst()
        }
        guard let first = tapTimes.first, tapTimes.count > 1 else {
            say(String(localized: "Tap tempo"), String(localized: "Keep tapping the beat"))
            return
        }
        let beat = now.timeIntervalSince(first) / Double(tapTimes.count - 1)
        guard beat > 0 else { return }
        let tempo = min(200, max(60, (60 / beat).rounded()))
        tempoKnob = (tempo - 60) / 140
    }

    /// The bar the step keys show, kept inside the pattern.
    var visibleBar: Int {
        min(stepPage, selectedPattern.bars - 1)
    }

    /// One bar, two, four, then back to one.
    func cycleBars() {
        history.record(project)
        let next = switch selectedPattern.bars {
        case 1: 2
        case 2: 4
        default: 1
        }
        project.editPattern(for: selectedGroup) { $0.setBars(next) }
        selectedStep = min(selectedStep, selectedTrackSteps - 1)
        stepPage = min(stepPage, next - 1)
        trackShift = min(trackShift, selectedTrackSteps - 1)
        sendPattern()
        say(String(localized: "Pattern length"), next == 1 ? String(localized: "One bar") : String(localized: "\(next) bars"))
    }

    /// Flips the step keys to the next bar of a longer pattern.
    func showNextBar() {
        let bars = selectedPattern.bars
        guard bars > 1 else {
            say(String(localized: "One bar"), String(localized: "Press Bars for more"))
            return
        }
        stepPage = (visibleBar + 1) % bars
        say(String(localized: "Step keys"), String(localized: "Bar \(stepPage + 1) of \(bars)"))
    }

    /// Tracks shorter than the bar start over early and drift against the others.
    var trackLength: Double {
        get { Double(selectedTrackSteps - 1) / Double(max(1, selectedPattern.stepCount - 1)) }
        set {
            let steps = 1 + Int((newValue * Double(selectedPattern.stepCount - 1)).rounded())
            guard steps != selectedTrackSteps else { return }
            checkpoint(continuous: "track-length")
            let pad = selectedPadIndex
            project.editPattern(for: selectedGroup) { $0.setSteps(steps, forPad: pad) }
            selectedStep = min(selectedStep, steps - 1)
            trackShift = min(trackShift, steps - 1)
            sendPattern()
            say(String(localized: "Track length"), String(localized: "\(steps) steps, then repeats"))
        }
    }

    private var trackHitCount: Int {
        let end = selectedTrackSteps * Pattern.ticksPerStep
        return selectedPattern.notes.count { $0.pad == selectedPadIndex && $0.tick < end }
    }

    /// Spreads this many hits evenly over the track.
    var trackHits: Double {
        get { Double(trackHitCount) / Double(selectedTrackSteps) }
        set {
            let steps = selectedTrackSteps
            let hits = Int((newValue * Double(steps)).rounded())
            guard hits != trackHitCount else { return }
            checkpoint(continuous: "track-hits")
            let pad = selectedPadIndex
            let layout = Euclid.pattern(hits: hits, steps: steps, rotation: trackShift)
            project.editPattern(for: selectedGroup) { $0.setTrack(pad: pad, steps: layout) }
            sendPattern()
            say(String(localized: "Hits"), String(localized: "\(hits) spread evenly"))
        }
    }

    /// Slides the whole track later, wrapping at its end.
    var trackShiftKnob: Double {
        get { Double(trackShift) / Double(max(1, selectedTrackSteps - 1)) }
        set {
            let shift = Int((newValue * Double(selectedTrackSteps - 1)).rounded())
            guard shift != trackShift else { return }
            checkpoint(continuous: "track-shift")
            let pad = selectedPadIndex
            let offset = shift - trackShift
            project.editPattern(for: selectedGroup) { $0.rotateTrack(pad: pad, by: offset) }
            trackShift = shift
            sendPattern()
            say(String(localized: "Shift"), String(localized: "\(shift) steps later"))
        }
    }

    func clearPattern() {
        history.record(project)
        project.editPattern(for: selectedGroup) { $0.notes.removeAll() }
        sendPattern()
        say(String(localized: "Group \(selectedGroup.label)"), String(localized: "Pattern cleared"))
    }

    /// Hands the current patterns to the engine. `armedSlot` marks a note the user just played
    /// by hand, so the sequencer does not play it a second time in the same pass.
    func sendPattern(armedSlot: Int? = nil, armedTick: Int = 0) {
        var compiled = PatternCompiler.compile(project, swing: swing)
        if let armedSlot {
            let nextLoop = engine.playheadLoop + 1
            if let first = compiled.events.firstIndex(where: { $0.slot == armedSlot && $0.tick >= armedTick }) {
                // Repeats inside the same step stay silent along with the hit that starts them.
                let end = compiled.events[first].tick + Pattern.ticksPerStep
                for index in first..<compiled.events.count where compiled.events[index].slot == armedSlot && compiled.events[index].tick < end {
                    compiled.events[index].firstLoop = nextLoop
                }
            }
        }
        engine.setPattern(compiled.events, lengthInTicks: compiled.lengthInTicks)
        scheduleSave()
    }

    /// Writes a pad hit into the pattern at the nearest sixteenth.
    func recordNote(_ pad: Pad, velocity: Double = 1) {
        guard let tick = engine.playheadTick, tick >= 0 else { return }
        history.record(project)
        var pattern = selectedPattern
        // A short track wraps early, so the hit lands where that track is right now.
        let period = pattern.steps(forPad: pad.index) * Pattern.ticksPerStep
        let local = tick % period
        let snapped = Quantize.snap(tick: local, length: period)
        pattern.add(Note(tick: snapped, pad: pad.index, velocity: velocity))
        project.editPattern(for: selectedGroup) { $0 = pattern }
        let slot = SamplerEngine.slot(group: selectedGroup, pad: pad.index)
        // A note snapped forward is still ahead of the playhead and would sound twice.
        sendPattern(armedSlot: snapped > local ? slot : nil, armedTick: tick)
    }

    /// Reloads every pad and pattern after the project changed wholesale, as undo does.
    /// With `target`, sets up another engine the same way, as export does.
    func syncEngine(_ target: SamplerEngine? = nil) {
        let engine = target ?? self.engine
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
        pushMixer(to: engine)
        pushAmbient(to: engine)
        if target == nil {
            sendPattern()
        } else {
            let compiled = PatternCompiler.compile(project, swing: swing)
            engine.setPattern(compiled.events, lengthInTicks: compiled.lengthInTicks)
        }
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
            touched(.fader)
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

    private func pushMixer(to target: SamplerEngine? = nil) {
        let engine = target ?? self.engine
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
        if selectedPadIndex != pad.index { trackShift = 0 }
        selectedPadIndex = pad.index
        selectedStep = min(selectedStep, selectedTrackSteps - 1)
        if let layer = armedLayer, !pad.isEmpty {
            freeze(pad, intoLayer: layer)
            return
        }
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

    func install(_ buffer: SampleBuffer, for id: Sample.ID) {
        buffers[id] = buffer
        peaks[id] = buffer.peaks(count: 96)
    }

    /// Puts new audio on a pad, replacing whatever was there.
    /// With `keeping`, the pad holds on to its play mode, pitch and choke.
    func assign(_ buffer: SampleBuffer, named name: String, toPad index: Int, audition: Bool = true, keeping old: Pad? = nil) {
        guard let groupIndex = project.groups.firstIndex(where: { $0.id == selectedGroup }),
              let padIndex = project.groups[groupIndex].pads.firstIndex(where: { $0.index == index })
        else { return }
        history.record(project)
        let sample = Sample(name: name, fileName: "\(UUID().uuidString).wav")
        project.samples.append(sample)
        var pad = Pad(index: index, sampleID: sample.id)
        if let old {
            pad.playMode = old.playMode
            pad.pitch = old.pitch
            pad.chokeGroup = old.chokeGroup
        }
        project.groups[groupIndex].pads[padIndex] = pad
        install(buffer, for: sample.id)
        let slot = SamplerEngine.slot(group: selectedGroup, pad: index)
        engine.load(buffer, slot: slot)
        engine.configure(slot: slot, pad: project.groups[groupIndex].pads[padIndex])
        if audition { engine.trigger(slot: slot) }
        // A layer frozen from this pad must follow it to the new sound.
        pushAmbient()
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
        remember(buffer, named: name)
        say(String(localized: "Pad \(pad.index + 1)"), String(localized: "Recorded"))
    }

    /// Loads an audio file onto the selected pad.
    /// Loads a sound file into a pad: the one touched last, or the one a file was dropped on.
    func importSample(from url: URL, toPad index: Int? = nil) {
        let index = index ?? selectedPadIndex
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do {
            let buffer = try SampleBuffer(contentsOf: url)
            assign(buffer, named: url.deletingPathExtension().lastPathComponent, toPad: index)
            remember(buffer, named: url.deletingPathExtension().lastPathComponent)
            say(String(localized: "Pad \(index + 1)"), String(localized: "Imported"))
        } catch {
            say(String(localized: "Import"), String(localized: "Could not read that file"))
        }
    }

    func select(_ group: GroupID) {
        selectedGroup = group
        trackShift = 0
        selectedStep = min(selectedStep, selectedTrackSteps - 1)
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
            stopClock()
            say(String(localized: "Play"), String(localized: "Stopped"))
        } else {
            sendPattern()
            engine.play(fromTick: 0)
            isPlaying = true
            startClock(afterBeats: 0)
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
            startClock(afterBeats: 4)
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
        trackShift = 0
        selectedStep = min(selectedStep, selectedTrackSteps - 1)
        syncEngine()
        say(String(localized: "Undo"), String(localized: "Done"))
    }

    // MARK: Dark Ambient

    /// One key in, one key out. It works on whatever is loaded, with no setup.
    func toggleAmbient() {
        if isAmbient && isAsleep {
            // The sleep timer faded the sound out; the same key brings it back.
            isAsleep = false
            engine.setAmbientMaster(1, fadeSeconds: 3)
            say(String(localized: "Ambient"), String(localized: "On"))
            return
        }
        if isAmbient {
            colorway = .standard
            armedLayer = nil
            cancelSleep()
            engine.setAmbientMaster(0, fadeSeconds: 2)
            say(String(localized: "Ambient"), String(localized: "Off"))
        } else {
            colorway = .darkAmbient
            isAsleep = false
            if project.ambient.isEmpty { fillLayersAutomatically() }
            pushAmbient()
            engine.setAmbientMaster(1, fadeSeconds: 3)
            say(String(localized: "Ambient"), project.ambient.isEmpty ? String(localized: "Record a sound first") : String(localized: "On"))
        }
    }

    /// Takes the longest sounds of the selected group: more material makes a richer drone.
    private func fillLayersAutomatically() {
        let candidates = pads
            .filter { !$0.isEmpty }
            .sorted { length(of: $0) > length(of: $1) }
            .prefix(AmbientSettings.layerCount)
        for (index, pad) in candidates.enumerated() {
            project.ambient.layers[index] = AmbientLayer(group: selectedGroup, pad: pad.index)
        }
        scheduleSave()
    }

    private func length(of pad: Pad) -> Int {
        pad.sampleID.flatMap { buffers[$0]?.frameCount } ?? 0
    }

    func layerName(_ index: Int) -> String? {
        guard let layer = project.ambient.layers[index],
              let pad = project.group(layer.group)?.pads.first(where: { $0.index == layer.pad })
        else { return nil }
        return name(of: pad)
    }

    /// First tap arms the layer for a pad; a second tap empties it.
    func tapLayer(_ index: Int) {
        if armedLayer == index {
            history.record(project)
            project.ambient.layers[index] = nil
            armedLayer = nil
            pushAmbient()
            scheduleSave()
            say(String(localized: "Layer \(index + 1)"), String(localized: "Empty"))
        } else {
            armedLayer = index
            say(String(localized: "Layer \(index + 1)"), String(localized: "Tap a pad. Again to empty"))
        }
    }

    private func freeze(_ pad: Pad, intoLayer index: Int) {
        history.record(project)
        project.ambient.layers[index] = AmbientLayer(group: selectedGroup, pad: pad.index)
        armedLayer = nil
        pushAmbient()
        scheduleSave()
        say(String(localized: "Layer \(index + 1)"), name(of: pad) ?? "")
    }

    /// Changes one ambient knob and tells the display in plain words.
    func setAmbient(_ keyPath: WritableKeyPath<AmbientSettings, Double>, to value: Double, title: String) {
        checkpoint(continuous: title)
        project.ambient[keyPath: keyPath] = value
        pushAmbient()
        scheduleSave()
        turned(title, to: value)
    }

    func scaleName(_ scale: AmbientScale) -> String {
        switch scale {
        case .minor: String(localized: "Minor")
        case .major: String(localized: "Major")
        case .pentatonic: String(localized: "Pentatonic")
        }
    }

    func cycleScale() {
        history.record(project)
        let all = AmbientScale.allCases
        project.ambient.scale = all[((all.firstIndex(of: project.ambient.scale) ?? 0) + 1) % all.count]
        pushAmbient()
        scheduleSave()
        say(String(localized: "Scale"), scaleName(project.ambient.scale))
    }

    /// Off, then 15, 30 and 60 minutes.
    func cycleSleep() {
        let next: Int? = switch sleepMinutes {
        case nil: 15
        case 15: 30
        case 30: 60
        default: nil
        }
        cancelSleep()
        sleepMinutes = next
        guard let next else {
            say(String(localized: "Sleep"), String(localized: "Off. Plays forever"))
            return
        }
        say(String(localized: "Sleep"), String(localized: "Fades out in \(next) minutes"))
        sleepTask = Task {
            try? await Task.sleep(for: .seconds(next * 60))
            guard !Task.isCancelled else { return }
            engine.setAmbientMaster(0, fadeSeconds: 30)
            if isPlaying { togglePlay() }
            isAsleep = true
            sleepMinutes = nil
            say(String(localized: "Sleep"), String(localized: "Good night"))
        }
    }

    private func cancelSleep() {
        sleepTask?.cancel()
        sleepTask = nil
        sleepMinutes = nil
    }

    /// Records ten seconds of the device's own output onto a free pad.
    func resample() {
        guard !isResampling else { return }
        isResampling = true
        engine.startCapture(seconds: 10)
        say(String(localized: "Resample"), String(localized: "Recording ten seconds"))
        Task {
            var buffer: SampleBuffer?
            for _ in 0..<80 where buffer == nil {
                try? await Task.sleep(for: .milliseconds(250))
                buffer = engine.takeCapture()
            }
            isResampling = false
            guard let buffer else {
                say(String(localized: "Resample"), String(localized: "Nothing was recorded"))
                return
            }
            let target = pads.first { $0.isEmpty }?.index ?? selectedPadIndex
            selectedPadIndex = target
            recordingCount += 1
            assign(buffer, named: String(localized: "Drone \(recordingCount)"), toPad: target, audition: false)
            say(String(localized: "Pad \(target + 1)"), String(localized: "Resampled"))
        }
    }

    private func pushAmbient(to target: SamplerEngine? = nil) {
        let engine = target ?? self.engine
        let settings = project.ambient
        for index in 0..<AmbientSettings.layerCount {
            let layer = settings.layers[index]
            let pad = layer.flatMap { layer in project.group(layer.group)?.pads.first { $0.index == layer.pad } }
            let slot = layer.flatMap { layer in pad?.isEmpty == false ? SamplerEngine.slot(group: layer.group, pad: layer.pad) : nil }
            engine.setAmbientLayer(index, slot: slot, gain: slot == nil ? 0 : 1, pitchRatio: AmbientSettings.pitchRatio(forLayer: index))
        }
        engine.setAmbientGrains(size: settings.grainSeconds, density: settings.grainsPerSecond, spray: settings.spray, reverse: settings.reverse)
        engine.setAmbientTone(drift: settings.drift, shimmer: settings.shimmer, sub: settings.sub, space: settings.space)
        engine.setAmbientScale(settings.scale.ratios)
    }

    /// MORE opens a menu of pages; from a page it goes back to the menu, from the menu it closes.
    func toggleMore() {
        let title = String(localized: "More")
        isLearning = false
        deleteArmed = false
        if !showsMore {
            showsMore = true
            morePage = .menu
            say(title, String(localized: "Pick a page"))
        } else if morePage == .menu {
            showsMore = false
            say(title, String(localized: "Closed"))
        } else {
            morePage = .menu
            say(title, String(localized: "Back to the pages"))
        }
    }

    func open(_ page: MorePage) {
        showsMore = true
        morePage = page
        switch page {
        case .menu: say(String(localized: "More"), String(localized: "Pick a page"))
        case .sound: say(String(localized: "Sound"), String(localized: "Shape the pad touched last"))
        case .steps: say(String(localized: "Steps"), String(localized: "Tap steps on and off"))
        case .track: say(String(localized: "Track"), String(localized: "Knobs edit the marked step"))
        case .song: say(String(localized: "Song"), String(localized: "Four scenes. Copy, then change"))
        case .midi: say(String(localized: "MIDI"), String(localized: "Teach knobs, see devices"))
        case .files: say(String(localized: "Files"), project.name)
        }
    }

    func turned(_ title: String, to value: Double) {
        say(title, value.formatted(.percent.precision(.fractionLength(0))))
    }
}
