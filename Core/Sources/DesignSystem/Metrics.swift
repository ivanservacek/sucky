import CoreGraphics

/// Shared layout constants. Sizes derive from available space; these are only limits.
public enum Metrics {
    /// Smallest allowed touch target for any key, in points.
    public static let minimumKeySize: CGFloat = 44
    /// Gap between two units of the modular grid.
    public static let gridSpacing: CGFloat = 6
    /// Margin between the device body edge and its controls.
    public static let bodyPadding: CGFloat = 12
    public static let cornerRadius: CGFloat = 4
    /// How far a key cap sinks when pressed.
    public static let keyTravel: CGFloat = 3
    public static let outlineWidth: CGFloat = 1

    /// Key size for a grid that must fit `columns` keys into `width`, never below the minimum.
    public static func keySize(forWidth width: CGFloat, columns: Int, spacing: CGFloat) -> CGFloat {
        guard columns > 0 else { return minimumKeySize }
        let available = width - spacing * CGFloat(columns - 1)
        return max(minimumKeySize, (available / CGFloat(columns)).rounded(.down))
    }
}
