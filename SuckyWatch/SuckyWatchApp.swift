import SwiftUI

@main
struct SuckyWatchApp: App {
    @State private var state = WatchState()

    var body: some Scene {
        WindowGroup {
            RemoteScreen()
                .environment(state)
                .task { await state.start() }
        }
    }
}
