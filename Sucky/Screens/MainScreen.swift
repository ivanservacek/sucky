import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

/// The whole device: display on one part of the body, playing surface on the other.
struct MainScreen: View {
    /// Twelve keys of a hardware keyboard laid out like the pads: three rows of four.
    private static let padKeys: [Character] = Array("1234qwerasdf")

    @Environment(DeviceState.self) private var state
    @FocusState private var hasKeyboardFocus: Bool

    var body: some View {
        @Bindable var state = state
        DeviceLayout(expandsDisplay: state.showsMore || state.isAmbient, minimumSurfaceHeight: PlayingSurface.minimumHeight) { showsPanel in
            GeometryReader { proxy in
            VStack(spacing: Metrics.bodyPadding) {
                DisplayStrip(state.readout)
                    // With a panel the strip takes a share of the height, so a short body still fits both.
                    .frame(maxHeight: showsPanel ? min(120, max(64, proxy.size.height * 0.25)) : .infinity)
                if showsPanel {
                    if state.showsMore {
                        switch state.morePage {
                        case .menu: MoreMenuPanel()
                        case .files: FilesPanel()
                        case .sound: PadEditorPanel()
                        case .steps: StepKeysPanel()
                        case .track: TrackToolsPanel()
                        case .song: SongPanel()
                        case .midi: MidiPanel()
                        }
                    } else if state.isAmbient {
                        AmbientLayersPanel()
                    } else {
                        StepGridPanel()
                    }
                }
            }
            }
        } surface: {
            PlayingSurface()
                // On its own view: two file dialogs on one view cancel each other out.
                .fileMover(isPresented: $state.showsExporter, file: state.exportURL) { result in
                    if case .success = result {
                        state.exportFinished(saved: true)
                    } else {
                        state.exportFinished(saved: false)
                    }
                }
                // Closing the dialog without saving reports nothing, so watch for it going away.
                .onChange(of: state.showsExporter) { _, isShowing in
                    if !isShowing, state.exportURL != nil {
                        state.exportFinished(saved: false)
                    }
                }
        }
        .environment(\.colorway, state.colorway)
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyboardFocus)
        .onAppear { hasKeyboardFocus = true }
        .onKeyPress(phases: [.down, .up]) { press in
            guard press.modifiers.isEmpty,
                  let character = press.characters.lowercased().first,
                  let index = Self.padKeys.firstIndex(of: character),
                  state.pads.indices.contains(index)
            else { return .ignored }
            if press.phase == .down {
                state.press(state.pads[index])
            } else {
                state.release(state.pads[index])
            }
            return .handled
        }
        .fileImporter(isPresented: $state.showsImporter, allowedContentTypes: [.audio]) { result in
            if case .success(let url) = result {
                state.importSample(from: url)
            }
        }
    }
}

private struct MainScreenPreview: View {
    @State private var state: DeviceState

    /// The state is prepared before the first frame, so snapshots never catch a transition.
    init(ambient: Bool = false, page: DeviceState.MorePage? = nil) {
        let state = DeviceState()
        if ambient { state.colorway = .darkAmbient }
        if let page {
            if page == .steps || page == .track {
                for step in [0, 4, 6, 12] { state.toggleStep(step) }
            }
            state.open(page)
        }
        _state = State(initialValue: state)
    }

    var body: some View {
        MainScreen()
            .environment(state)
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

#Preview("More, iPhone", traits: .fixedLayout(width: 393, height: 760)) {
    MainScreenPreview(page: .sound)
}

#Preview("More, Duo half-folded", traits: .fixedLayout(width: 700, height: 760)) {
    MainScreenPreview(page: .sound)
        .environment(\.simulatedFold, .horizontal)
}

#Preview("More, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .sound)
}

#Preview("Steps, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .steps)
}

#Preview("Track, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .track)
}

#Preview("Track, Duo half-folded", traits: .fixedLayout(width: 700, height: 760)) {
    MainScreenPreview(page: .track)
        .environment(\.simulatedFold, .horizontal)
}

#Preview("Song, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .song)
}

#Preview("MIDI, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .midi)
}

#Preview("More menu, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .menu)
}

#Preview("Files, Duo closed", traits: .fixedLayout(width: 382, height: 657)) {
    MainScreenPreview(page: .files)
}

#Preview("Track, iPad", traits: .fixedLayout(width: 1180, height: 820)) {
    MainScreenPreview(page: .track)
}

#Preview("Sound, Mac", traits: .fixedLayout(width: 900, height: 640)) {
    MainScreenPreview(page: .sound)
}

#Preview("Steps, Duo open", traits: .fixedLayout(width: 760, height: 700)) {
    MainScreenPreview(page: .steps)
        .environment(\.simulatedFold, .vertical)
}

#Preview("Files, Duo half-folded", traits: .fixedLayout(width: 700, height: 760)) {
    MainScreenPreview(page: .files)
        .environment(\.simulatedFold, .horizontal)
}

#Preview("Sound, Duo open", traits: .fixedLayout(width: 760, height: 700)) {
    MainScreenPreview(page: .sound)
        .environment(\.simulatedFold, .vertical)
}
