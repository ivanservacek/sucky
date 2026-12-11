import DesignSystem
import SwiftUI

/// The empty device body shown until the main surface arrives in Phase 2.
struct ReadyView: View {
    @Environment(\.colorway) private var colorway

    var body: some View {
        VStack(spacing: 8) {
            // The wordmark is a brand name and is never translated.
            Text(verbatim: "SUCKY")
                .font(.largeTitle.monospaced().weight(.bold))
                .foregroundStyle(colorway.palette.accent)
            PrintedLabel("Ready")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(colorway.palette.body)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Standard") {
    ReadyView()
}

#Preview("Dark Ambient") {
    ReadyView()
        .environment(\.colorway, .darkAmbient)
}
