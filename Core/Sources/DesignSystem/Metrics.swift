import CoreGraphics

/// Shared layout constants. Sizes derive from available space; these are only limits.
public enum Metrics {
    /// Smallest allowed touch target for any key, in points.
    public static let minimumKeySize: CGFloat = 44

    /// Key size for a grid that must fit `columns` keys into `width`, never below the minimum.
    public static func keySize(forWidth width: CGFloat, columns: Int, spacing: CGFloat) -> CGFloat {
        guard columns > 0 else { return minimumKeySize }
        let available = width - spacing * CGFloat(columns - 1)
        return max(minimumKeySize, (available / CGFloat(columns)).rounded(.down))
    }
}
