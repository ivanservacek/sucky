import DesignSystem
import Model
import SwiftUI

/// MORE, files page: move between projects, start, copy or remove one, and export the loop.
struct FilesPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
            PrintedLabel(verbatim: state.project.name)
            PrintedLabel("Project \(state.projectPosition) of \(max(1, state.projectNames.count))")
            if state.isCloudLibrary {
                PrintedLabel("Saved in iCloud Drive")
            } else {
                PrintedLabel("Saved on this device, in Files")
            }
            UnitGrid(columns: 4) {
                DeviceKey("Prev", symbol: "chevron.left") {
                    state.stepProject(by: -1)
                }
                DeviceKey("Next", symbol: "chevron.right") {
                    state.stepProject(by: 1)
                }
                DeviceKey("New", symbol: "plus") {
                    state.newProject()
                }
                DeviceKey("Copy", symbol: "plus.square.on.square") {
                    state.duplicateProject()
                }
                DeviceKey("Delete", symbol: "trash", role: state.deleteArmed ? .accent : .standard, isLit: state.deleteArmed) {
                    state.deleteProject()
                }
                .unitSpan(2)
                DeviceKey("Export", symbol: "square.and.arrow.down", isLit: state.isExporting) {
                    state.exportLoop()
                }
                if state.hasLoop {
                    // The system's own share button, dressed as a key.
                    ShareLink(item: SharedLoop(state: state), preview: SharePreview(state.project.name)) {
                        Text("Share")
                    }
                    .buttonStyle(DeviceKeyStyle("Share", symbol: "square.and.arrow.up"))
                } else {
                    // Nothing to share yet: an ordinary key that says so, with no sheet.
                    DeviceKey("Share", symbol: "square.and.arrow.up") {
                        state.say(String(localized: "Share"), String(localized: "Record a beat first"))
                    }
                }
            }
        }
    }
}
