import DesignSystem
import Model
import SwiftUI

/// The MORE panel: shapes the sound on the pad touched last.
struct PadEditorPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        let pad = state.selectedPad ?? Pad(index: state.selectedPadIndex)
        // Four rows of controls come first. The label and the waveform appear when there is room.
        let controls = 4 * Metrics.minimumKeySize + 3 * Metrics.gridSpacing
        return GeometryReader { proxy in
            VStack(alignment: .leading, spacing: Metrics.gridSpacing) {
                let showsWaveform = proxy.size.height >= controls + 60
                if showsWaveform {
                    if pad.isEmpty {
                        PrintedLabel("Pad \(pad.index + 1) is empty. Hold it to record")
                    } else {
                        PrintedLabel(verbatim: "\(pad.index + 1) \(state.name(of: pad) ?? "")")
                    }
                    WaveformView(peaks: state.selectedPeaks, start: pad.trimStart, end: pad.trimEnd)
                }
                UnitGrid(columns: 4) {
                    Knob("Start", value: trimBinding(\.trimStart, title: String(localized: "Start")))
                    Knob("End", value: trimBinding(\.trimEnd, title: String(localized: "End")))
                    Knob("Pitch", value: pitchBinding)
                    DeviceKey("Import", symbol: "square.and.arrow.down") {
                        state.showsImporter = true
                    }
                    modeKey("One shot", .oneShot, pad)
                    modeKey("Hold", .gate, pad)
                    modeKey("Loop", .loop, pad)
                    DeviceKey("Choke", isLit: pad.chokeGroup != nil) {
                        state.editSelectedPad(
                            String(localized: "Choke"),
                            pad.chokeGroup == nil ? String(localized: "Cuts other choke pads") : String(localized: "Off"),
                            undoable: true
                        ) { $0.chokeGroup = $0.chokeGroup == nil ? 1 : nil }
                    }
                    DeviceKey("Slice", symbol: "scissors") {
                        state.sliceAcrossPads()
                    }
                    .unitSpan(2)
                    DeviceKey("Fit", symbol: "arrow.left.and.right", isLit: state.isStretching) {
                        state.fitToTempo()
                    }
                    .unitSpan(2)
                    DeviceKey("Sound −", symbol: "chevron.left") {
                        state.browseSound(by: -1)
                    }
                    DeviceKey("Sound +", symbol: "chevron.right") {
                        state.browseSound(by: 1)
                    }
                    DeviceKey("Forget", symbol: "trash", role: state.forgetArmed ? .accent : .standard, isLit: state.forgetArmed) {
                        state.forgetSound()
                    }
                    .unitSpan(2)
                }
                // With room to spare, the waveform gets a real share of it.
                .frame(minHeight: controls, maxHeight: showsWaveform ? max(controls, proxy.size.height * 0.7) : .infinity)
                .layoutPriority(1)
            }
        }
    }

    private func modeKey(_ title: LocalizedStringResource, _ mode: PlayMode, _ pad: Pad) -> some View {
        DeviceKey(title, isLit: pad.playMode == mode) {
            state.editSelectedPad(String(localized: "Play mode"), String(localized: title), undoable: true) { $0.playMode = mode }
        }
    }

    private func trimBinding(_ keyPath: WritableKeyPath<Pad, Double>, title: String) -> Binding<Double> {
        Binding {
            state.selectedPad?[keyPath: keyPath] ?? 0
        } set: { value in
            state.editSelectedPad(title, value.formatted(.percent.precision(.fractionLength(0)))) { $0[keyPath: keyPath] = value }
        }
    }

    /// The knob covers two octaves down to two octaves up, in whole semitones.
    private var pitchBinding: Binding<Double> {
        let range = Pad.pitchRange
        let span = range.upperBound - range.lowerBound
        return Binding {
            ((state.selectedPad?.pitch ?? 0) - range.lowerBound) / span
        } set: { value in
            let semitones = (range.lowerBound + value * span).rounded()
            state.editSelectedPad(
                String(localized: "Pitch"),
                String(localized: "\(Int(semitones)) semitones")
            ) { $0.pitch = semitones }
        }
    }
}

/// The sample's outline. The part that plays is bright, the trimmed parts are dim.
struct WaveformView: View {
    @Environment(\.colorway) private var colorway
    let peaks: [Float]
    let start: Double
    let end: Double

    var body: some View {
        let palette = colorway.palette
        Canvas { graphics, size in
            guard !peaks.isEmpty else { return }
            let lower = min(start, end)
            let upper = max(start, end)
            let step = size.width / CGFloat(peaks.count)
            for (index, peak) in peaks.enumerated() {
                let position = Double(index) / Double(peaks.count)
                let height = max(1, CGFloat(peak) * size.height)
                let bar = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: max(1, step - 1), height: height)
                let isPlayed = position >= lower && position < upper
                graphics.fill(Path(bar), with: .color(isPlayed ? palette.displayInk : palette.displayInk.opacity(0.2)))
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.display, in: .rect(cornerRadius: Metrics.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Waveform"))
        .accessibilityValue(Text("Plays from \(Int(min(start, end) * 100)) to \(Int(max(start, end) * 100)) percent"))
    }
}
