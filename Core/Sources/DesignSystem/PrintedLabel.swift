import SwiftUI

/// Tiny uppercase technical text printed directly on the device body.
public struct PrintedLabel: View {
    @Environment(\.colorway) private var colorway
    private let text: LocalizedStringResource

    public init(_ text: LocalizedStringResource) {
        self.text = text
    }

    public var body: some View {
        Text(text)
            .font(.caption2.monospaced().weight(.medium))
            .textCase(.uppercase)
            .tracking(1.5)
            .foregroundStyle(colorway.palette.ink)
    }
}

#Preview("Standard") {
    PrintedLabel("Ready")
        .padding()
        .background(Palette.standard.body)
}

#Preview("Dark Ambient") {
    PrintedLabel("Ready")
        .padding()
        .background(Palette.darkAmbient.body)
        .environment(\.colorway, .darkAmbient)
}
