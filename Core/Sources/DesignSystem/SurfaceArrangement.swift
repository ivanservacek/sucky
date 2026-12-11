import SwiftUI

/// Where the display area and the playing surface land inside the device body.
///
/// Derived only from the available size and the fold, never from device idiom or orientation.
public struct SurfaceArrangement: Equatable, Sendable {
    /// The axis along which display and surface are laid out.
    public var axis: Axis
    public var displayFrame: CGRect
    public var surfaceFrame: CGRect
    /// Whether there is room for the secondary panel next to the display strip.
    public var showsPanel: Bool
    /// The seam between the two parts of the body, when it reads as a hinged unit.
    public var seam: CGRect?

    /// Narrower than this in portrait, the body shows one surface at a time.
    public static let panelMinimumWidth: CGFloat = 500

    public static func resolve(
        size: CGSize,
        fold: CGRect?,
        expandsDisplay: Bool = false,
        minimumSurfaceHeight: CGFloat = 0,
        spacing: CGFloat = Metrics.bodyPadding
    ) -> SurfaceArrangement {
        let half = spacing / 2
        if let fold, (0...size.width).contains(fold.midX), (0...size.height).contains(fold.midY) {
            if fold.width >= fold.height {
                // Horizontal crease: display above, playing surface below.
                return SurfaceArrangement(
                    axis: .vertical,
                    displayFrame: CGRect(x: 0, y: 0, width: size.width, height: max(0, fold.minY - half)),
                    surfaceFrame: CGRect(x: 0, y: fold.maxY + half, width: size.width, height: max(0, size.height - fold.maxY - half)),
                    showsPanel: true,
                    seam: fold
                )
            }
            return SurfaceArrangement(
                axis: .horizontal,
                displayFrame: CGRect(x: 0, y: 0, width: max(0, fold.minX - half), height: size.height),
                surfaceFrame: CGRect(x: fold.maxX + half, y: 0, width: max(0, size.width - fold.maxX - half), height: size.height),
                showsPanel: true,
                seam: fold
            )
        }
        if size.width > size.height {
            let width = max(0, (size.width - spacing) / 2)
            return SurfaceArrangement(
                axis: .horizontal,
                displayFrame: CGRect(x: 0, y: 0, width: width, height: size.height),
                surfaceFrame: CGRect(x: width + spacing, y: 0, width: width, height: size.height),
                showsPanel: true,
                seam: nil
            )
        }
        // A narrow body shows the panel only on request, and gives it room by shrinking the keys.
        let showsPanel = size.width >= panelMinimumWidth || expandsDisplay
        var displayHeight = showsPanel
            ? (size.height * (size.width >= panelMinimumWidth ? 0.4 : 0.45)).rounded()
            : max(72, (size.height * 0.15).rounded())
        // The keys below must stay full touch targets, so the display yields first.
        displayHeight = max(72, min(displayHeight, size.height - spacing - minimumSurfaceHeight))
        return SurfaceArrangement(
            axis: .vertical,
            displayFrame: CGRect(x: 0, y: 0, width: size.width, height: displayHeight),
            surfaceFrame: CGRect(x: 0, y: displayHeight + spacing, width: size.width, height: max(0, size.height - displayHeight - spacing)),
            showsPanel: showsPanel,
            seam: nil
        )
    }
}
