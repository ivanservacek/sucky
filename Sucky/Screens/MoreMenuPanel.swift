import DesignSystem
import SwiftUI

/// What MORE opens first: one named key for every page of advanced controls.
struct MoreMenuPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        UnitGrid(columns: 3) {
            DeviceKey("Sound", symbol: "waveform") { state.open(.sound) }
            DeviceKey("Steps", symbol: "square.grid.4x3.fill") { state.open(.steps) }
            DeviceKey("Track", symbol: "dial.medium") { state.open(.track) }
            DeviceKey("Song", symbol: "arrow.right.to.line") { state.open(.song) }
            DeviceKey("MIDI", symbol: "pianokeys") { state.open(.midi) }
            DeviceKey("Files", symbol: "folder") { state.open(.files) }
        }
    }
}
