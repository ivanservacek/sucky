import SwiftUI

/// What the display strip says right now. All text arrives already localized.
public struct DisplayReadout: Sendable, Equatable {
    /// Big numerals, usually the tempo.
    public var numeral: String
    public var numeralCaption: String
    /// Plain words naming what the user touched.
    public var title: String
    /// Plain words giving its value.
    public var value: String
    public var isPlaying: Bool
    public var isRecording: Bool

    public init(numeral: String, numeralCaption: String, title: String, value: String, isPlaying: Bool = false, isRecording: Bool = false) {
        self.numeral = numeral
        self.numeralCaption = numeralCaption
        self.title = title
        self.value = value
        self.isPlaying = isPlaying
        self.isRecording = isRecording
    }
}

/// The segmented LCD at the top of the device.
public struct DisplayStrip: View {
    @Environment(\.colorway) private var colorway
    private let readout: DisplayReadout

    public init(_ readout: DisplayReadout) {
        self.readout = readout
    }

    public var body: some View {
        let palette = colorway.palette
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                SegmentNumeral(readout.numeral)
                Text(verbatim: readout.numeralCaption)
                    .typeface(size: 8)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(verbatim: readout.title)
                    .typeface(size: 10)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(verbatim: readout.value)
                    .typeface(size: 15, strong: true)
                    .lineLimit(2)
                    .minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    Circle()
                        .fill(readout.isRecording ? palette.accent : palette.displayInk.opacity(0.15))
                        .frame(width: 7, height: 7)
                    Rectangle()
                        .fill(readout.isPlaying ? palette.displayInk : palette.displayInk.opacity(0.15))
                        .frame(width: 7, height: 7)
                }
                .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Mascot(isPlaying: readout.isPlaying)
        }
        .textCase(.uppercase)
        .minimumScaleFactor(0.6)
        .foregroundStyle(palette.displayInk)
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.display, in: .rect(cornerRadius: Metrics.cornerRadius))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(readout.title), \(readout.value), \(readout.numeral) \(readout.numeralCaption)"))
        .accessibilityAddTraits(.updatesFrequently)
    }
}

#Preview("Display") {
    DisplayStrip(DisplayReadout(numeral: "120", numeralCaption: "BPM", title: "Pad 1", value: "Kick", isPlaying: true))
        .frame(height: 110)
        .padding()
        .background(Palette.standard.body)
}

#Preview("Display, Dark Ambient") {
    DisplayStrip(DisplayReadout(numeral: "60", numeralCaption: "BPM", title: "Drift", value: "Slow", isRecording: true))
        .frame(height: 110)
        .padding()
        .background(Palette.darkAmbient.body)
        .environment(\.colorway, .darkAmbient)
}
