import DesignSystem
import SwiftUI

/// MORE, third page: locks for the step touched last, then tools for the whole track.
struct TrackToolsPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        @Bindable var state = state
        // Four rows of keys need the whole panel on a small body; the display already
        // names the pad and step, so the printed label only shows when there is room.
        let roomForLabel = Metrics.minimumKeySize * 4 + Metrics.gridSpacing * 4 + 20
        GeometryReader { proxy in
            VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
                if proxy.size.height >= roomForLabel {
                    PrintedLabel("Pad \(state.selectedPadIndex + 1), step \(state.selectedStep + 1)")
                }
                UnitGrid(columns: 4) {
                    Knob("Chance", value: $state.stepChance)
                    Knob("Repeat", value: $state.stepRepeat)
                    Knob("Pitch", value: $state.stepPitch)
                    Knob("Loud", value: $state.stepLoudness)

                    Knob("Nudge", value: $state.stepNudge)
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

                    DeviceKey("Tap", symbol: "hand.tap") {
                        state.tapTempo()
                    }
                    DeviceKey("Bars", symbol: "plus.rectangle.on.rectangle") {
                        state.cycleBars()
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
