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
