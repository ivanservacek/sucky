import SwiftUI

/// Tiny uppercase technical text printed directly on the device body.
public struct PrintedLabel: View {
    @Environment(\.colorway) private var colorway
    private let text: Text

    public init(_ text: LocalizedStringResource) {
        self.text = Text(text)
    }

    /// A label for user data such as sample names, which is never translated.
    public init(verbatim text: String) {
        self.text = Text(verbatim: text)
    }

    public var body: some View {
        text
            .font(Typeface.label())
            .textCase(.uppercase)
            .tracking(1)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(colorway.palette.ink)
    }
}

#Preview("Standard") {
    PrintedLabel(verbatim: "Ready")
        .padding()
        .background(Palette.standard.body)
}

#Preview("Dark Ambient") {
    PrintedLabel(verbatim: "Ready")
        .padding()
        .background(Palette.darkAmbient.body)
        .environment(\.colorway, .darkAmbient)
}
