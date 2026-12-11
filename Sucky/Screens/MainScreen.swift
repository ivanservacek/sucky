import DesignSystem
import SwiftUI

/// The whole device: display on one part of the body, playing surface on the other.
struct MainScreen: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        DeviceLayout { showsPanel in
            VStack(spacing: Metrics.bodyPadding) {
                DisplayStrip(state.readout)
                    .frame(maxHeight: showsPanel ? 140 : .infinity)
                if showsPanel {
                    if state.isAmbient {
                        AmbientLayersPanel()
                    } else {
                        StepGridPanel()
                    }
                }
            }
        } surface: {
            PlayingSurface()
        }
        .environment(\.colorway, state.colorway)
    }
}

private struct MainScreenPreview: View {
    @State private var state = DeviceState()
    var ambient = false

    var body: some View {
        MainScreen()
            .environment(state)
            .onAppear { if ambient { state.colorway = .darkAmbient } }
    }
}

#Preview("iPhone", traits: .fixedLayout(width: 393, height: 760)) {
    MainScreenPreview()
}

#Preview("Duo closed", traits: .fixedLayout(width: 360, height: 740)) {
    MainScreenPreview()
}

#Preview("Duo open", traits: .fixedLayout(width: 760, height: 700)) {
    MainScreenPreview()
        .environment(\.simulatedFold, .vertical)
}

#Preview("Duo half-folded", traits: .fixedLayout(width: 700, height: 760)) {
    MainScreenPreview()
        .environment(\.simulatedFold, .horizontal)
}

#Preview("iPad", traits: .fixedLayout(width: 1180, height: 820)) {
    MainScreenPreview()
}

#Preview("Mac", traits: .fixedLayout(width: 900, height: 640)) {
    MainScreenPreview()
}

#Preview("Dark Ambient, Duo half-folded", traits: .fixedLayout(width: 700, height: 760)) {
    MainScreenPreview(ambient: true)
        .environment(\.simulatedFold, .horizontal)
}

#Preview("Dark Ambient, iPhone", traits: .fixedLayout(width: 393, height: 760)) {
    MainScreenPreview(ambient: true)
}
