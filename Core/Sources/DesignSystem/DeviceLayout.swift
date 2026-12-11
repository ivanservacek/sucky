import SwiftUI

/// A fold that previews pretend the display has, since the canvas has no hinge.
public enum SimulatedFold: Sendable {
    /// Crease running top to bottom, as on an open foldable held flat.
    case vertical
    /// Crease running side to side, as in the half-folded pose.
    case horizontal

    func frame(in size: CGSize) -> CGRect {
        switch self {
        case .vertical: CGRect(x: size.width / 2, y: 0, width: 0, height: size.height)
        case .horizontal: CGRect(x: 0, y: size.height / 2, width: size.width, height: 0)
        }
    }
}

extension EnvironmentValues {
    /// Set only in previews to exercise fold-aware layouts.
    @Entry public var simulatedFold: SimulatedFold?
}

/// The device body. Places the display area and the playing surface for any size and fold,
/// keeping every control clear of the hinge.
public struct DeviceLayout<Display: View, Surface: View>: View {
    @Environment(\.colorway) private var colorway
    @Environment(\.simulatedFold) private var simulatedFold
    private let display: (_ showsPanel: Bool) -> Display
    private let surface: () -> Surface

    private let expandsDisplay: Bool
    private let minimumSurfaceHeight: CGFloat

    /// - Parameters:
    ///   - expandsDisplay: Ask for the panel even on a narrow body.
    ///   - minimumSurfaceHeight: Height the playing surface needs to keep every key tappable.
    public init(
        expandsDisplay: Bool = false,
        minimumSurfaceHeight: CGFloat = 0,
        @ViewBuilder display: @escaping (_ showsPanel: Bool) -> Display,
        @ViewBuilder surface: @escaping () -> Surface
    ) {
        self.expandsDisplay = expandsDisplay
        self.minimumSurfaceHeight = minimumSurfaceHeight
        self.display = display
        self.surface = surface
    }

    public var body: some View {
        GeometryReader { proxy in
            let arrangement = SurfaceArrangement.resolve(size: proxy.size, fold: fold(in: proxy), expandsDisplay: expandsDisplay, minimumSurfaceHeight: minimumSurfaceHeight)
            ZStack(alignment: .topLeading) {
                if let seam = arrangement.seam {
                    Seam(axis: arrangement.axis)
                        .placed(in: seam.insetBy(dx: seam.width > 0 ? 0 : -0.5, dy: seam.height > 0 ? 0 : -0.5))
                }
                display(arrangement.showsPanel)
                    .placed(in: arrangement.displayFrame)
                surface()
                    .placed(in: arrangement.surfaceFrame)
            }
        }
        .padding(Metrics.bodyPadding)
        .background(colorway.palette.body, ignoresSafeAreaEdges: .all)
        .animation(.default, value: colorway)
    }

    /// The hinge region in this view's coordinate space, widened by its margins while folded.
    private func fold(in proxy: GeometryProxy) -> CGRect? {
        if let simulatedFold { return simulatedFold.frame(in: proxy.size) }
        guard let region = proxy.reservedRegions(kind: .division).first else { return nil }
        guard region.isActive else { return region.frame }
        let margins = region.margins
        return CGRect(
            x: region.frame.minX - margins.leading,
            y: region.frame.minY - margins.top,
            width: region.frame.width + margins.leading + margins.trailing,
            height: region.frame.height + margins.top + margins.bottom
        )
    }
}

/// The line where the two halves of a hinged body meet.
private struct Seam: View {
    @Environment(\.colorway) private var colorway
    let axis: Axis

    var body: some View {
        Rectangle()
            .fill(colorway.palette.outline)
            .accessibilityHidden(true)
    }
}

private extension View {
    func placed(in frame: CGRect) -> some View {
        self.frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }
}
