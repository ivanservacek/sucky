import SwiftUI

/// A rotary control for a value from 0 to 1. Drag up or down to turn it.
public struct Knob: View {
    @Environment(\.colorway) private var colorway
    @Binding private var value: Double
    @State private var dragStart: Double?
    private let title: LocalizedStringResource

    public init(_ title: LocalizedStringResource, value: Binding<Double>) {
        self.title = title
        self._value = value
    }

    public var body: some View {
        let palette = colorway.palette
        VStack(spacing: 3) {
            Circle()
                .fill(palette.key)
                .overlay { Circle().strokeBorder(palette.outline, lineWidth: Metrics.outlineWidth) }
                .overlay {
                    // Pointer sweeps 270 degrees, like a potentiometer.
                    GeometryReader { proxy in
                        Capsule()
                            .fill(palette.accent)
                            .frame(width: 3, height: proxy.size.height * 0.32)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                            .padding(.top, 3)
                            .rotationEffect(.degrees(-135 + 270 * value))
                    }
                }
                .aspectRatio(1, contentMode: .fit)
            PrintedLabel(title)
        }
        .frame(minWidth: Metrics.minimumKeySize, maxWidth: .infinity, minHeight: Metrics.minimumKeySize, maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    let start = dragStart ?? value
                    dragStart = start
                    value = min(1, max(0, start - drag.translation.height / 160))
                }
                .onEnded { _ in dragStart = nil }
        )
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

#Preview("Knob") {
    @Previewable @State var value = 0.4
    Knob("Level", value: $value)
        .frame(width: 88, height: 88)
        .padding()
        .background(Palette.standard.body)
}
