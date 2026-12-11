import DesignSystem
import SwiftUI

/// Secondary panel in Dark Ambient mode: the four drone layers.
struct AmbientLayersPanel: View {
    @Environment(\.colorway) private var colorway

    var body: some View {
        let palette = colorway.palette
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            PrintedLabel("Layers")
            ForEach(1...4, id: \.self) { layer in
                HStack(spacing: Metrics.gridSpacing) {
                    PrintedLabel(verbatim: String(layer))
                    Rectangle()
                        .strokeBorder(palette.outline, lineWidth: Metrics.outlineWidth)
                }
                .frame(maxHeight: .infinity)
            }
            PrintedLabel("Hold a pad to freeze it into a layer")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Layers, empty. Hold a pad to freeze it into a layer"))
    }
}
