import DesignSystem
import Model
import SwiftUI

/// The sixteen step keys of the pad touched last. Place inside a four-column `UnitGrid`.
struct StepKeys: View {
    @Environment(DeviceState.self) private var state
    let playhead: Int?
    /// Labels the step the lock knobs work on.
    var marksSelection = false
    /// Which of the sixteen visible keys to draw, so a panel can put other keys between rows.
    var range = 0..<16

    var body: some View {
        let pattern = state.selectedPattern
        let padIndex = state.selectedPadIndex
        let trackSteps = state.selectedTrackSteps
        let first = state.visibleBar * 16
        ForEach(first + range.lowerBound..<first + range.upperBound, id: \.self) { step in
            DeviceKey(
                verbatim: String(step + 1),
                // A word, not a color, marks the step being edited, so it never reads as "on".
                caption: marksSelection && state.selectedStep == step ? Text("Edit") : nil,
                role: playhead == step ? .dark : .standard,
                isLit: pattern.hasNote(step: step, pad: padIndex)
            ) {
                state.toggleStep(step)
            }
            // Steps past the end of a shortened track never play.
            .disabled(step >= trackSteps)
            .opacity(step >= trackSteps ? 0.3 : 1)
        }
    }
}

/// Secondary panel: the sixteen steps of the pad touched last, one row per beat.
struct StepGridPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            if state.selectedPattern.notes.isEmpty {
                PrintedLabel("Press record and tap pads")
            } else {
                PrintedLabel("Steps for pad \(state.selectedPadIndex + 1)")
            }
            // Redraws with the display so the playhead moves without storing it in the model.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !state.isPlaying)) { _ in
                UnitGrid(columns: 4) {
                    StepKeys(playhead: state.isPlaying ? state.playheadStep() : nil)
                    Knob("Swing", value: $state.swing)
                    DeviceKey("Click", symbol: "metronome", isLit: state.metronomeOn) {
                        state.toggleMetronome()
                    }
                    DeviceKey("Bar", symbol: "rectangle.split.3x1") {
                        state.showNextBar()
                    }
                    DeviceKey("Clear", symbol: "trash") {
                        state.clearPattern()
                    }
                }
            }
        }
        .onChange(of: state.swing) { state.swingChanged() }
    }
}

/// MORE, second page: the step keys with one column of tools beside them, so a long
/// pattern can be paged and cleared without leaving the page, even on a small body.
struct StepKeysPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !state.isPlaying)) { _ in
            let playhead = state.isPlaying ? state.playheadStep() : nil
            UnitGrid(columns: 5) {
                StepKeys(playhead: playhead, marksSelection: true, range: 0..<4)
                DeviceKey("Bar", symbol: "rectangle.split.3x1") {
                    state.showNextBar()
                }
                StepKeys(playhead: playhead, marksSelection: true, range: 4..<8)
                DeviceKey("Bars", symbol: "plus.rectangle.on.rectangle") {
                    state.cycleBars()
                }
                StepKeys(playhead: playhead, marksSelection: true, range: 8..<12)
                DeviceKey("Click", symbol: "metronome", isLit: state.metronomeOn) {
                    state.toggleMetronome()
                }
                StepKeys(playhead: playhead, marksSelection: true, range: 12..<16)
                DeviceKey("Clear", symbol: "trash") {
                    state.clearPattern()
                }
            }
        }
    }
}
