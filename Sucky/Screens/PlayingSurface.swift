import DesignSystem
import Model
import SwiftUI

/// Everything the hands touch: knobs, fader, group and mode keys, transport and the twelve pads.
/// The order never changes between layouts, so nothing has to be relearned.
struct PlayingSurface: View {
    /// Seven rows of the smallest allowed keys.
    static let minimumHeight = 7 * Metrics.minimumKeySize + 6 * Metrics.gridSpacing

    @Environment(DeviceState.self) private var state

    var body: some View {
        @Bindable var state = state
        UnitGrid(columns: 4) {
            Knob("Level", value: $state.level)
            Knob("Tempo", value: $state.tempoKnob)
            Fader(faderTitle, value: $state.faderValue)
                .unitSpan(2)

            ForEach(GroupID.allCases) { group in
                DeviceKey("Group \(group.label)", isLit: state.selectedGroup == group) {
                    state.select(group)
                }
            }

            DeviceKey("Keys", symbol: "pianokeys", isLit: state.mode == .keys) {
                state.select(state.mode == .keys ? .pads : .keys)
            }
            DeviceKey("FX", symbol: "waveform.path", isLit: state.mode == .fx) {
                state.select(state.mode == .fx ? .pads : .fx)
            }
            DeviceKey("Ambient", symbol: "moon", isLit: state.isAmbient) {
                state.toggleAmbient()
            }
            DeviceKey("More", symbol: "ellipsis", isLit: state.showsMore) {
                state.toggleMore()
            }

            DeviceKey(state.isPlaying ? "Stop" : "Play", symbol: state.isPlaying ? "stop.fill" : "play.fill", role: .dark, isLit: state.isPlaying) {
                state.togglePlay()
            }
            DeviceKey("Record", symbol: "circle.fill", role: .accent, isLit: state.isRecording) {
                state.toggleRecord()
            }
            DeviceKey("Sample", symbol: "mic.fill", role: .dark, isLit: state.isSampling) {
                state.sample()
            }
            DeviceKey("Undo", symbol: "arrow.uturn.backward") {
                state.undo()
            }

            switch state.mode {
            case .pads: padKeys
            case .keys: noteKeys
            case .fx: effectKeys
            }
        }
        .onChange(of: state.level) { state.levelChanged() }
    }

    /// The fader's printed label names what it moves for the selected group.
    private var faderTitle: LocalizedStringResource {
        switch state.faderTarget {
        case .level: "Fader: level"
        case .pitch: "Fader: pitch"
        case .filter: "Fader: filter"
        case .send: "Fader: FX send"
        }
    }

    @ViewBuilder private var padKeys: some View {
        ForEach(state.pads) { pad in
            DeviceKey(
                verbatim: String(pad.index + 1),
                caption: state.name(of: pad).map { Text(verbatim: $0) } ?? Text("Empty"),
                isLit: state.recordingPadIndex == pad.index || (state.showsMore && state.selectedPadIndex == pad.index)
            ) {
                state.press(pad)
            } onRelease: {
                state.release(pad)
            }
            // A sound file dragged from Files or the Finder lands on the pad it is dropped on.
            .dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                state.importSample(from: url, toPad: pad.index)
                return true
            }
        }
    }

    /// Keys mode: twelve semitones of the pad touched last.
    @ViewBuilder private var noteKeys: some View {
        ForEach(0..<PadGroup.padCount, id: \.self) { semitones in
            DeviceKey(verbatim: "+\(semitones)", caption: Text("Note")) {
                state.pressKey(semitones)
            } onRelease: {
                state.releaseKey()
            }
        }
    }

    /// FX mode: five effects to hold, three switches, four send effects.
    @ViewBuilder private var effectKeys: some View {
        ForEach(PunchKind.allCases, id: \.self) { kind in
            DeviceKey(verbatim: state.punchName(kind), caption: Text("Hold"), role: .dark, isLit: state.heldPunch == kind) {
                state.holdPunch(kind)
            } onRelease: {
                state.releasePunch(kind)
            }
        }
        DeviceKey("Duck", isLit: state.project.ducking) {
            state.toggleDucking()
        }
        DeviceKey("Squash", isLit: state.project.compressor) {
            state.toggleCompressor()
        }
        DeviceKey(verbatim: state.faderTargetName(state.faderTarget), caption: Text("Fader moves")) {
            state.cycleFaderTarget()
        }
        ForEach(SendEffectKind.allCases, id: \.self) { kind in
            DeviceKey(verbatim: state.sendEffectName(kind), caption: Text("Send effect"), isLit: state.project.sendEffect == kind) {
                state.select(kind)
            }
        }
    }
}
