import SwiftUI

/// The small pixel face that lives in the display. It blinks when idle and sings while playing.
public struct Mascot: View {
    @Environment(\.colorway) private var colorway
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let isPlaying: Bool

    public init(isPlaying: Bool) {
        self.isPlaying = isPlaying
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: colorway == .darkAmbient ? 1.5 : 0.4)) { context in
            let tick = reduceMotion ? 1 : Int(context.date.timeIntervalSinceReferenceDate / 0.4)
            Canvas { graphics, size in
                let unit = min(size.width, size.height) / 7
                let origin = CGPoint(x: (size.width - unit * 7) / 2, y: (size.height - unit * 7) / 2)
                for pixel in Self.pixels(isPlaying: isPlaying, tick: tick) {
                    let rect = CGRect(x: origin.x + CGFloat(pixel.x) * unit, y: origin.y + CGFloat(pixel.y) * unit, width: unit, height: unit)
                    graphics.fill(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(colorway.palette.displayInk))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    /// Lit pixels of a 7 by 7 face for the given animation tick.
    static func pixels(isPlaying: Bool, tick: Int) -> [(x: Int, y: Int)] {
        let blinking = !isPlaying && tick % 8 == 0
        var pixels: [(x: Int, y: Int)] = blinking
            ? [(1, 2), (2, 2), (4, 2), (5, 2)]
            : [(1, 1), (1, 2), (2, 1), (2, 2), (4, 1), (4, 2), (5, 1), (5, 2)]
        if isPlaying && tick % 2 == 0 {
            // Open mouth.
            pixels += [(2, 4), (3, 4), (4, 4), (2, 5), (4, 5), (2, 6), (3, 6), (4, 6)]
        } else {
            pixels += [(1, 4), (2, 5), (3, 5), (4, 5), (5, 4)]
        }
        return pixels
    }
}

#Preview("Mascot") {
    HStack {
        Mascot(isPlaying: false)
        Mascot(isPlaying: true)
    }
    .frame(height: 60)
    .padding()
    .background(Palette.standard.display)
}
