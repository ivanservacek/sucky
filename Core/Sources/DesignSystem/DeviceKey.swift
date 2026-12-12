import SwiftUI

/// A hardware-style key. Fires on touch down so pads respond without delay.
public struct DeviceKey: View {
    public enum Role: Sendable {
        case standard, dark, accent
    }

    @State private var isPressed = false
    private let title: Text
    private let caption: Text?
    private let symbol: String?
    private let role: Role
    private let isLit: Bool
    private let onPress: () -> Void
    private let onRelease: () -> Void

    public init(
        _ title: LocalizedStringResource,
        symbol: String? = nil,
        role: Role = .standard,
        isLit: Bool = false,
        onPress: @escaping () -> Void,
        onRelease: @escaping () -> Void = {}
    ) {
        self.init(title: Text(title), caption: nil, symbol: symbol, role: role, isLit: isLit, onPress: onPress, onRelease: onRelease)
    }

    /// A key whose legend is user data, such as a pad number and its sample name.
    public init(
        verbatim title: String,
        caption: Text? = nil,
        role: Role = .standard,
        isLit: Bool = false,
        onPress: @escaping () -> Void,
        onRelease: @escaping () -> Void = {}
    ) {
        self.init(title: Text(verbatim: title), caption: caption, symbol: nil, role: role, isLit: isLit, onPress: onPress, onRelease: onRelease)
    }

    private init(title: Text, caption: Text?, symbol: String?, role: Role, isLit: Bool, onPress: @escaping () -> Void, onRelease: @escaping () -> Void) {
        self.title = title
        self.caption = caption
        self.symbol = symbol
        self.role = role
        self.isLit = isLit
        self.onPress = onPress
        self.onRelease = onRelease
    }

    public var body: some View {
        KeyCap(title: title, caption: caption, symbol: symbol, role: role, isLit: isLit, isPressed: isPressed)
        .frame(minWidth: Metrics.minimumKeySize, maxWidth: .infinity, minHeight: Metrics.minimumKeySize, maxHeight: .infinity)
        .contentShape(.rect)
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in
                    guard !isPressed else { return }
                    isPressed = true
                    onPress()
                }
                .onEnded { _ in
                    isPressed = false
                    onRelease()
                }
        )
        .sensoryFeedback(.impact(weight: .light), trigger: isPressed) { _, pressed in pressed }
        // With large text sizes, holding a key shows its legend big in the middle of the screen.
        .accessibilityShowsLargeContentViewer {
            if let symbol {
                Image(systemName: symbol)
            }
            title
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(caption ?? Text(verbatim: ""))
        .accessibilityAddTraits(isLit ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction {
            onPress()
            onRelease()
        }
    }
}

/// The drawn key: a cap that sinks into its well when pressed, with its legend.
struct KeyCap: View {
    @Environment(\.colorway) private var colorway
    let title: Text
    let caption: Text?
    let symbol: String?
    let role: DeviceKey.Role
    let isLit: Bool
    let isPressed: Bool

    var body: some View {
        let palette = colorway.palette
        let shape = RoundedRectangle(cornerRadius: Metrics.cornerRadius)
        ZStack {
            // The well the cap travels into.
            shape.fill(palette.outline)
            shape.fill(fill(palette))
                .overlay { shape.strokeBorder(palette.outline, lineWidth: Metrics.outlineWidth) }
                .overlay(alignment: .topTrailing) {
                    if isLit {
                        Circle().fill(role == .accent ? palette.ink : palette.accent)
                            .frame(width: 6, height: 6)
                            .padding(6)
                    }
                }
                .overlay(alignment: .bottomLeading) { legend(palette) }
                .padding(.bottom, Metrics.keyTravel)
                .offset(y: isPressed ? Metrics.keyTravel : 0)
        }
    }

    private func legend(_ palette: Palette) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .bold))
            }
            title
                .typeface(size: 10, strong: true)
            caption?
                .typeface(size: 8)
        }
        .textCase(.uppercase)
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .foregroundStyle(ink(palette))
        .padding(5)
    }

    private func fill(_ palette: Palette) -> Color {
        switch role {
        case .standard: palette.key
        case .dark: palette.strongKey
        case .accent: palette.accent
        }
    }

    private func ink(_ palette: Palette) -> Color {
        switch role {
        case .standard: palette.ink
        case .dark: palette.strongKeyInk
        case .accent: palette.display
        }
    }
}

/// Makes a system button, such as a share link, look and feel like a device key.
/// The style carries the legend, so the button's own label is not drawn.
public struct DeviceKeyStyle: ButtonStyle {
    private let title: LocalizedStringResource
    private let symbol: String?

    public init(_ title: LocalizedStringResource, symbol: String? = nil) {
        self.title = title
        self.symbol = symbol
    }

    public func makeBody(configuration: Configuration) -> some View {
        KeyCap(title: Text(title), caption: nil, symbol: symbol, role: .standard, isLit: false, isPressed: configuration.isPressed)
            .frame(minWidth: Metrics.minimumKeySize, maxWidth: .infinity, minHeight: Metrics.minimumKeySize, maxHeight: .infinity)
            .contentShape(.rect)
            .accessibilityLabel(Text(title))
    }
}

#Preview("Keys") {
    HStack(spacing: Metrics.gridSpacing) {
        DeviceKey(verbatim: "1", caption: Text(verbatim: "Kick"), onPress: {})
        DeviceKey(verbatim: "Play", role: .dark, isLit: true, onPress: {})
        DeviceKey(verbatim: "Record", role: .accent, onPress: {})
    }
    .frame(height: 88)
    .padding()
    .background(Palette.standard.body)
}

#Preview("Keys, Dark Ambient") {
    HStack(spacing: Metrics.gridSpacing) {
        DeviceKey(verbatim: "1", caption: Text(verbatim: "Kick"), onPress: {})
        DeviceKey(verbatim: "Play", role: .dark, isLit: true, onPress: {})
        DeviceKey(verbatim: "Record", role: .accent, onPress: {})
    }
    .frame(height: 88)
    .padding()
    .background(Palette.darkAmbient.body)
    .environment(\.colorway, .darkAmbient)
}
