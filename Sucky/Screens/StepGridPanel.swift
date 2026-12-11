import DesignSystem
import Model
import SwiftUI

/// Secondary panel: sixteen steps for each of the four groups.
struct StepGridPanel: View {
    @Environment(DeviceState.self) private var state
    @Environment(\.colorway) private var colorway

    var body: some View {
        let palette = colorway.palette
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            PrintedLabel("Steps")
            ForEach(GroupID.allCases) { group in
                HStack(spacing: 3) {
                    PrintedLabel(verbatim: group.label)
                    ForEach(0..<16, id: \.self) { step in
                        Rectangle()
                            .strokeBorder(step % 4 == 0 ? palette.ink : palette.outline, lineWidth: Metrics.outlineWidth)
                            .background(group == state.selectedGroup ? palette.key : .clear)
                    }
                }
                .frame(maxHeight: .infinity)
            }
            PrintedLabel("Press record and tap pads")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Steps, empty. Press record and tap pads"))
    }
}
