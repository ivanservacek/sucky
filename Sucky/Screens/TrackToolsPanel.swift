import DesignSystem
import SwiftUI

/// MORE, third page: locks for the step touched last, then tools for the whole track.
struct TrackToolsPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        @Bindable var state = state
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            PrintedLabel("Pad \(state.selectedPadIndex + 1), step \(state.selectedStep + 1)")
            UnitGrid(columns: 4) {
                Knob("Chance", value: $state.stepChance)
                Knob("Repeat", value: $state.stepRepeat)
                Knob("Pitch", value: $state.stepPitch)
                Knob("Loud", value: $state.stepLoudness)

                Knob("Length", value: $state.trackLength)
                Knob("Hits", value: $state.trackHits)
                Knob("Shift", value: $state.trackShiftKnob)
                Knob("Swing", value: $state.swing)

                DeviceKey("Prev", symbol: "chevron.left") {
                    state.moveStep(by: -1)
                }
                DeviceKey("Next", symbol: "chevron.right") {
                    state.moveStep(by: 1)
                }
                DeviceKey("Click", symbol: "metronome", isLit: state.metronomeOn) {
                    state.toggleMetronome()
                }
                DeviceKey("Clear", symbol: "trash") {
                    state.clearPattern()
                }
            }
        }
        .onChange(of: state.swing) { state.swingChanged() }
    }
}
