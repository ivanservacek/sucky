import SwiftUI

@main
struct SuckyApp: App {
    @State private var state = DeviceState()

    var body: some Scene {
        WindowGroup {
            MainScreen()
                .environment(state)
                #if os(macOS)
                .frame(minWidth: 420, minHeight: 620)
                #endif
        }
        #if os(macOS)
        .windowResizability(.contentMinSize)
        #endif
    }
}
