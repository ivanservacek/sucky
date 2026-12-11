import DesignSystem
import Remote
import SwiftUI

/// The watch app: transport on the first page, then the twelve pads four at a time.
struct RemoteScreen: View {
    private static let padsPerPage = 4

    @Environment(WatchState.self) private var state

    var body: some View {
        let colorway: Colorway = state.status?.isAmbient == true ? .darkAmbient : .standard
        Group {
            if let status = state.status {
                TabView {
                    TransportPage(status: status)
                    ForEach(0..<pageCount(for: status), id: \.self) { page in
                        PadPage(status: status, firstPad: page * Self.padsPerPage)
                    }
                }
                .tabViewStyle(.verticalPage)
            } else {
                WaitingView()
            }
        }
        .background(colorway.palette.body)
        .environment(\.colorway, colorway)
    }

    private func pageCount(for status: RemoteStatus) -> Int {
        (status.padNames.count + Self.padsPerPage - 1) / Self.padsPerPage
    }
}

/// Shown until the phone has said anything.
private struct WaitingView: View {
    @Environment(\.colorway) private var colorway

    var body: some View {
        VStack(spacing: 8) {
            // The wordmark is a brand name and is never translated.
            Text(verbatim: "SUCKY")
                .font(.title2.monospaced().weight(.bold))
                .foregroundStyle(colorway.palette.accent)
            PrintedLabel("Open Sucky on iPhone")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
    }
}

private struct TransportPage: View {
    @Environment(WatchState.self) private var state
    let status: RemoteStatus

    var body: some View {
        VStack(spacing: Metrics.gridSpacing) {
            PrintedLabel(verbatim: "\(Int(status.tempo)) BPM · \(status.groupLabel)")
            UnitGrid(columns: 2) {
                DeviceKey(status.isPlaying ? "Stop" : "Play", symbol: status.isPlaying ? "stop.fill" : "play.fill", role: .dark, isLit: status.isPlaying) {
                    state.togglePlay()
                }
                DeviceKey("Record", symbol: "circle.fill", role: .accent, isLit: status.isRecording) {
                    state.send(.record)
                }
                DeviceKey("Slower", symbol: "minus") {
                    state.nudgeTempo(by: -2)
                }
                DeviceKey("Faster", symbol: "plus") {
                    state.nudgeTempo(by: 2)
                }
            }
        }
        .padding(.horizontal, 4)
    }
}

private struct PadPage: View {
    @Environment(WatchState.self) private var state
    let status: RemoteStatus
    let firstPad: Int

    var body: some View {
        UnitGrid(columns: 2) {
            ForEach(firstPad..<min(firstPad + 4, status.padNames.count), id: \.self) { index in
                let name = status.padNames[index]
                DeviceKey(
                    verbatim: String(index + 1),
                    caption: name.isEmpty ? Text("Empty") : Text(verbatim: name)
                ) {
                    state.send(.pad(index: index, isDown: true))
                } onRelease: {
                    state.send(.pad(index: index, isDown: false))
                }
                .opacity(name.isEmpty ? 0.4 : 1)
            }
        }
        .padding(.horizontal, 4)
    }
}

private let previewStatus = RemoteStatus(
    isPlaying: true,
    isRecording: false,
    isAmbient: false,
    tempo: 120,
    groupLabel: "A",
    padNames: ["Kick", "Snare", "Clap", "", "Open Hat", "Tom", "Rim", "Cowbell", "Bass", "Stab", "Blip", "Noise"]
)

#Preview("Transport") {
    RemoteScreen()
        .environment(WatchState(status: previewStatus))
}

#Preview("Pads") {
    PadPage(status: previewStatus, firstPad: 0)
        .environment(WatchState(status: previewStatus))
        .background(Palette.standard.body)
}

#Preview("Waiting") {
    RemoteScreen()
        .environment(WatchState())
}
