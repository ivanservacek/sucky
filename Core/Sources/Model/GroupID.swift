/// The four pad groups of the device. Order is the order printed on the body.
public enum GroupID: String, Codable, Sendable, CaseIterable, Identifiable {
    case a, b, c, d

    public var id: String { rawValue }

    /// The single uppercase letter printed on the group key.
    public var label: String { rawValue.uppercased() }
}
