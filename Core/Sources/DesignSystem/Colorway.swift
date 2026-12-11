import SwiftUI

/// The two bodies the device ships in.
public enum Colorway: String, Sendable, CaseIterable, Codable {
    case standard
    case darkAmbient

    public var palette: Palette {
        switch self {
        case .standard: .standard
        case .darkAmbient: .darkAmbient
        }
    }
}

extension EnvironmentValues {
    /// The colorway every hardware-style control draws itself in.
    @Entry public var colorway: Colorway = .standard
}
