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
            Fader("Fader", value: $state.fader)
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
            }
        }
        .onChange(of: state.level) { state.levelChanged() }
        .onChange(of: state.fader) { _, value in state.turned(String(localized: "Fader"), to: value) }
    }
}
