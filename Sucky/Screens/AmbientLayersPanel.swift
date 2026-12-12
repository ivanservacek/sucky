import DesignSystem
import Model
import SwiftUI

/// Secondary panel in Dark Ambient mode: slow visuals above, the four layers and their sound below.
struct AmbientLayersPanel: View {
    @Environment(DeviceState.self) private var state

    var body: some View {
        let settings = state.project.ambient
        GeometryReader { proxy in
        // The visual appears as soon as four full rows of controls leave room for it.
        let controlsMinimum = 4 * Metrics.minimumKeySize + 3 * Metrics.gridSpacing
        let showsVisual = proxy.size.height >= controlsMinimum + 40
        VStack(spacing: Metrics.gridSpacing) {
            if showsVisual {
                AmbientVisual(activeLayers: settings.layers.map { $0 != nil }, drift: settings.drift)
                    .frame(minHeight: 34)
            }
            UnitGrid(columns: 4) {
                ForEach(0..<AmbientSettings.layerCount, id: \.self) { index in
                    DeviceKey(
                        verbatim: String(index + 1),
                        caption: state.layerName(index).map { Text(verbatim: $0) } ?? Text("Layer"),
                        role: state.armedLayer == index ? .dark : .standard,
                        isLit: settings.layers[index] != nil
                    ) {
                        state.tapLayer(index)
                    }
                }
                knob("Drift", \.drift)
                knob("Grain", \.grain)
                knob("Density", \.density)
                knob("Spray", \.spray)
                knob("Shimmer", \.shimmer)
                knob("Sub", \.sub)
                knob("Space", \.space)
                knob("Reverse", \.reverse)
                DeviceKey(verbatim: state.scaleName(settings.scale), caption: Text("Scale")) {
                    state.cycleScale()
                }
                DeviceKey("Sleep", symbol: "moon.zzz", isLit: state.sleepMinutes != nil) {
                    state.cycleSleep()
                }
                DeviceKey("Resample", symbol: "arrow.triangle.2.circlepath", isLit: state.isResampling) {
                    state.resample()
                }
                .unitSpan(2)
            }
            // The controls stay compact so the visual gets the rest of a tall panel.
            // The stack shares height evenly unless told the controls come first; without
            // the floor the rows shrink below a finger and the knobs run into the keys.
            .frame(
                minHeight: showsVisual ? controlsMinimum : nil,
                maxHeight: showsVisual ? max(controlsMinimum, min(4 * 76, proxy.size.height * 0.75)) : .infinity
            )
            .layoutPriority(1)
        }
        }
    }

    private func knob(_ title: LocalizedStringResource, _ keyPath: WritableKeyPath<AmbientSettings, Double>) -> some View {
        Knob(title, value: Binding {
            state.project.ambient[keyPath: keyPath]
        } set: { value in
            state.setAmbient(keyPath, to: value, title: String(localized: title))
        })
    }
}

/// Slow lines, one per sounding layer, that breathe with the drift. Purely decorative.
struct AmbientVisual: View {
    @Environment(\.colorway) private var colorway
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let activeLayers: [Bool]
    let drift: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 12, paused: reduceMotion)) { context in
            let time = reduceMotion ? 0 : context.date.timeIntervalSinceReferenceDate
            Canvas { graphics, size in
                // Too little height means the body is narrow; the controls matter more.
                for (index, isActive) in activeLayers.enumerated() where isActive {
                    let base = size.height * (Double(index) + 1) / Double(activeLayers.count + 1)
                    var path = Path()
                    let steps = 48
                    for step in 0...steps {
                        let x = size.width * Double(step) / Double(steps)
                        let phase = time * (0.05 + 0.25 * drift) + Double(index) * 1.7
                        let swell = sin(Double(step) * 0.21 + phase) + 0.5 * sin(Double(step) * 0.07 - phase * 0.6)
                        let y = base + swell * size.height * 0.05 * (0.4 + drift)
                        if step == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                    }
                    graphics.stroke(path, with: .color(colorway.palette.displayInk.opacity(0.55)), lineWidth: 1.5)
                }
            }
        }
        .frame(maxHeight: .infinity)
        .background(colorway.palette.display, in: .rect(cornerRadius: Metrics.cornerRadius))
        .accessibilityHidden(true)
    }
}
