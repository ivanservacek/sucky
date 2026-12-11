import Model
import SwiftUI

@main
struct SuckyApp: App {
    @State private var state = DeviceState()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            MainScreen()
                .environment(state)
                .task { await state.startAudio() }
                .task { await state.startMidi() }
                .task { await state.startRemote() }
                .onChange(of: state.remoteStatus) { state.pushRemoteStatus() }
                .onChange(of: scenePhase) { _, phase in
                    // Leaving the app must never lose the beat.
                    if phase != .active { state.scheduleSave(after: .zero) }
                }
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 620)
                #endif
        }
        .commands {
            // The system Undo menu item drives the device's own history.
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") { state.undo() }
                    .keyboardShortcut("z")
            }
            CommandMenu("Transport") {
                Button(state.isPlaying ? "Stop" : "Play") { state.togglePlay() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Record") { state.toggleRecord() }
                    .keyboardShortcut("r")
                Button("Sample") { state.sample() }
                    .keyboardShortcut("m")
                Divider()
                Button("Ambient") { state.toggleAmbient() }
                    .keyboardShortcut("d")
                Button("More") { state.toggleMore() }
                    .keyboardShortcut("e")
                Divider()
                ForEach(Array(GroupID.allCases.enumerated()), id: \.element) { index, group in
                    Button("Group \(group.label)") { state.select(group) }
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                }
            }
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        #endif
    }
}
