import DesignSystem
import SwiftUI

/// MORE, fourth page: what is plugged in, teaching MIDI knobs to move controls, and export.
struct MidiPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            if state.midiSourceCount == 0 {
                PrintedLabel("No MIDI device connected")
            } else {
                PrintedLabel("MIDI devices connected: \(state.midiSourceCount)")
            }
            PrintedLabel("Notes \(DeviceState.firstPadNote) to \(DeviceState.firstPadNote + 47) play the pads")
            ForEach(DeviceState.LearnTarget.allCases, id: \.self) { target in
                if let number = state.controlMap.first(where: { $0.value == target })?.key {
                    PrintedLabel(verbatim: "\(state.learnName(target)): \(number)")
                }
            }
            Spacer(minLength: 0)
            UnitGrid(columns: 3) {
                DeviceKey("Learn", symbol: "dial.medium", isLit: state.isLearning) {
                    state.toggleLearn()
                }
                DeviceKey("Forget", symbol: "trash") {
                    state.forgetControls()
                }
                DeviceKey("Export", symbol: "square.and.arrow.up", isLit: state.isExporting) {
                    state.exportLoop()
                }
            }
            .frame(minHeight: Metrics.minimumKeySize, maxHeight: 76)
        }
    }
}
