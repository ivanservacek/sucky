import DesignSystem
import Model
import SwiftUI

/// MORE, fourth page: the four scenes, copying one into the next, and song mode.
struct SongPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            if state.project.songMode {
                PrintedLabel("Song: scenes with notes play in order")
            } else {
                PrintedLabel("Scene \(state.project.currentScene + 1) loops")
            }
            UnitGrid(columns: 4) {
                ForEach(0..<Project.sceneCount, id: \.self) { index in
                    DeviceKey(
                        verbatim: String(index + 1),
                        caption: Text("Scene"),
                        role: state.project.currentScene == index ? .dark : .standard,
                        isLit: state.project.sceneHasNotes(index)
                    ) {
                        state.selectScene(index)
                    }
                }
                DeviceKey("Copy to next", symbol: "plus.square.on.square") {
                    state.copySceneForward()
                }
                .unitSpan(2)
                DeviceKey("Song", symbol: "arrow.right.to.line", isLit: state.project.songMode) {
                    state.toggleSong()
                }
                .unitSpan(2)
            }
        }
    }
}
