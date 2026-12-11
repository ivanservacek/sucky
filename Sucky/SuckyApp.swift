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
                .onChange(of: scenePhase) { _, phase in
                    // Leaving the app must never lose the beat.
                    if phase != .active { state.scheduleSave(after: .zero) }
                }
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 620)
                #endif
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        #endif
    }
}
