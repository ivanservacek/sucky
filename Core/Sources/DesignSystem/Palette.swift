import SwiftUI

/// The colors of one device colorway. Color always means something, never decoration.
public struct Palette: Sendable, Equatable {
    public var body: Color
    public var ink: Color
    public var key: Color
    public var outline: Color
    public var accent: Color
    public var display: Color
    public var displayInk: Color
    /// Fill and legend of the emphasized keys (transport).
    public var strongKey: Color
    public var strongKeyInk: Color

    /// Light warm grey body with one loud orange accent.
    public static let standard = Palette(
        body: Color(red: 0.86, green: 0.85, blue: 0.82),
        ink: Color(red: 0.07, green: 0.07, blue: 0.07),
        key: Color(red: 0.96, green: 0.95, blue: 0.93),
        outline: Color(red: 0.55, green: 0.54, blue: 0.52),
        accent: Color(red: 1.00, green: 0.35, blue: 0.00),
        display: Color(red: 0.07, green: 0.07, blue: 0.07),
        displayInk: Color(red: 0.96, green: 0.95, blue: 0.93),
        strongKey: Color(red: 0.07, green: 0.07, blue: 0.07),
        strongKeyInk: Color(red: 0.96, green: 0.95, blue: 0.93)
    )

    /// Black body with a dim amber display, for Dark Ambient mode.
    public static let darkAmbient = Palette(
        body: Color(red: 0.05, green: 0.05, blue: 0.05),
        // Dim, but still 5:1 against the keys so small legends stay readable.
        ink: Color(red: 0.58, green: 0.55, blue: 0.50),
        key: Color(red: 0.09, green: 0.09, blue: 0.09),
        outline: Color(red: 0.20, green: 0.19, blue: 0.18),
        accent: Color(red: 0.80, green: 0.50, blue: 0.10),
        display: Color(red: 0.03, green: 0.03, blue: 0.02),
        displayInk: Color(red: 0.70, green: 0.45, blue: 0.10),
        strongKey: Color(red: 0.15, green: 0.14, blue: 0.13),
        strongKeyInk: Color(red: 0.62, green: 0.58, blue: 0.53)
    )
}
