import SwiftUI

/// Big seven-segment numerals for the display strip.
public struct SegmentNumeral: View {
    @Environment(\.colorway) private var colorway
    private let text: String

    public init(_ text: String) {
        self.text = text
    }

    public var body: some View {
        let ink = colorway.palette.displayInk
        HStack(spacing: 4) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                ZStack {
                    // Unlit segments stay faintly visible, like a real LCD.
                    SegmentShape(segments: SegmentShape.all).fill(ink.opacity(0.08))
                    SegmentShape(segments: SegmentShape.segments(for: character)).fill(ink)
                }
                .aspectRatio(0.55, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One seven-segment digit. Segments are indexed a through g, clockwise from the top, g in the middle.
struct SegmentShape: Shape {
    static let all: Set<Int> = [0, 1, 2, 3, 4, 5, 6]
    let segments: Set<Int>

    static func segments(for character: Character) -> Set<Int> {
        switch character {
        case "0": [0, 1, 2, 3, 4, 5]
        case "1": [1, 2]
        case "2": [0, 1, 6, 4, 3]
        case "3": [0, 1, 6, 2, 3]
        case "4": [5, 6, 1, 2]
        case "5": [0, 5, 6, 2, 3]
        case "6": [0, 5, 6, 4, 2, 3]
        case "7": [0, 1, 2]
        case "8": all
        case "9": [0, 1, 2, 3, 5, 6]
        case "-": [6]
        default: []
        }
    }

    func path(in rect: CGRect) -> Path {
        let t = rect.width * 0.18
        let gap = t * 0.15
        let halfHeight = (rect.height - t) / 2
        let horizontal = CGSize(width: rect.width - 2 * t - 2 * gap, height: t)
        let vertical = CGSize(width: t, height: halfHeight - t - 2 * gap)
        let origins: [CGPoint] = [
            CGPoint(x: t + gap, y: 0),
            CGPoint(x: rect.width - t, y: t + gap),
            CGPoint(x: rect.width - t, y: halfHeight + t + gap),
            CGPoint(x: t + gap, y: rect.height - t),
            CGPoint(x: 0, y: halfHeight + t + gap),
            CGPoint(x: 0, y: t + gap),
            CGPoint(x: t + gap, y: halfHeight),
        ]
        var path = Path()
        for index in segments.sorted() where index < origins.count {
            let isHorizontal = index == 0 || index == 3 || index == 6
            let origin = CGPoint(x: rect.minX + origins[index].x, y: rect.minY + origins[index].y)
            path.addRect(CGRect(origin: origin, size: isHorizontal ? horizontal : vertical))
        }
        return path
    }
}

#Preview("Numerals") {
    SegmentNumeral("120-")
        .frame(height: 60)
        .padding()
        .background(Palette.standard.display)
}
