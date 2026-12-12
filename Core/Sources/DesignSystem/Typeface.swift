import SwiftUI

/// The single technical family used on the device body: the system monospaced face in two weights.
public enum Typeface {
    /// Silkscreen-style label text.
    public static func label(size: CGFloat = 9) -> Font {
        .system(size: size, weight: .medium, design: .monospaced)
    }

    /// Heavier text for display messages and key legends that must stand out.
    public static func strong(size: CGFloat) -> Font {
        .system(size: size, weight: .bold, design: .monospaced)
    }
}

public extension View {
    /// Device text that follows the user's text size setting, up to `Typeface.largestScale`.
    /// Keys sit on a fixed grid, so text stops growing there; holding a key shows it large instead.
    func typeface(size: CGFloat, strong: Bool = false) -> some View {
        modifier(ScaledTypeface(size: size, strong: strong))
    }
}

public extension Typeface {
    /// How far device text grows with the system text size before the grid would break.
    static let largestScale: CGFloat = 1.5
}

private struct ScaledTypeface: ViewModifier {
    @ScaledMetric(relativeTo: .caption) private var scale: CGFloat = 1
    let size: CGFloat
    let strong: Bool

    func body(content: Content) -> some View {
        let scaled = size * min(max(scale, 1), Typeface.largestScale)
        content.font(strong ? Typeface.strong(size: scaled) : Typeface.label(size: scaled))
    }
}
