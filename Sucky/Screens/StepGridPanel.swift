import DesignSystem
import Model
import SwiftUI

/// Secondary panel: the sixteen steps of the pad touched last, one row per beat.
struct StepGridPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        @Bindable var state = state
        let pattern = state.selectedPattern
        let padIndex = state.selectedPadIndex
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            if pattern.notes.isEmpty {
                PrintedLabel("Press record and tap pads")
            } else {
                PrintedLabel("Steps for pad \(padIndex + 1)")
            }
            // Redraws with the display so the playhead moves without storing it in the model.
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !state.isPlaying)) { _ in
                let playhead = state.isPlaying ? state.playheadStep() : nil
                UnitGrid(columns: 4) {
                    ForEach(0..<16, id: \.self) { step in
                        DeviceKey(
                            verbatim: String(step + 1),
                            role: playhead == step ? .dark : .standard,
                            isLit: pattern.hasNote(step: step, pad: padIndex)
                        ) {
                            state.toggleStep(step)
                        }
                    }
                    Knob("Swing", value: $state.swing)
                    DeviceKey("Click", symbol: "metronome", isLit: state.metronomeOn) {
                        state.toggleMetronome()
                    }
                    DeviceKey("Clear", symbol: "trash") {
                        state.clearPattern()
                    }
                    .unitSpan(2)
                }
            }
        }
        .onChange(of: state.swing) { state.swingChanged() }
    }
}
