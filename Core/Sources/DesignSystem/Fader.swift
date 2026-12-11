import SwiftUI

/// The single performance fader, for a value from 0 to 1.
public struct Fader: View {
    @Environment(\.colorway) private var colorway
    @Binding private var value: Double
    private let title: LocalizedStringResource

    public init(_ title: LocalizedStringResource, value: Binding<Double>) {
        self.title = title
        self._value = value
    }

    public var body: some View {
        let palette = colorway.palette
        VStack(spacing: 3) {
            GeometryReader { proxy in
                let capWidth = max(18, proxy.size.width * 0.12)
                let travel = max(1, proxy.size.width - capWidth)
                ZStack(alignment: .leading) {
                    Rectangle()
                        .fill(palette.ink)
                        .frame(height: 2)
                    RoundedRectangle(cornerRadius: Metrics.cornerRadius)
                        .fill(palette.key)
                        .overlay { RoundedRectangle(cornerRadius: Metrics.cornerRadius).strokeBorder(palette.outline, lineWidth: Metrics.outlineWidth) }
                        .overlay { Rectangle().fill(palette.accent).frame(width: 2) }
                        .frame(width: capWidth)
                        .offset(x: travel * value)
                }
                .contentShape(.rect)
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            value = min(1, max(0, (drag.location.x - capWidth / 2) / travel))
                        }
                )
            }
            PrintedLabel(title)
        }
        .frame(minWidth: Metrics.minimumKeySize, maxWidth: .infinity, minHeight: Metrics.minimumKeySize, maxHeight: .infinity)
        .sensoryFeedback(.selection, trigger: Int(value * 20))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(Text(value, format: .percent.precision(.fractionLength(0))))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: value = min(1, value + 0.05)
            case .decrement: value = max(0, value - 0.05)
            @unknown default: break
            }
        }
    }
}

#Preview("Fader") {
    @Previewable @State var value = 0.7
    Fader("Fader", value: $value)
        .frame(width: 180, height: 88)
        .padding()
        .background(Palette.standard.body)
}
