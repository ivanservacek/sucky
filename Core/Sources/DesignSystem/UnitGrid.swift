import SwiftUI

/// The strict modular grid of the device: every control occupies whole units.
public struct UnitGrid: Layout {
    private let columns: Int
    private let spacing: CGFloat

    public init(columns: Int, spacing: CGFloat = Metrics.gridSpacing) {
        self.columns = max(1, columns)
        self.spacing = spacing
    }

    public func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let rows = rowCount(subviews)
        let fallback = Metrics.minimumKeySize
        let width = proposal.width ?? (CGFloat(columns) * fallback + CGFloat(columns - 1) * spacing)
        let height = proposal.height ?? (CGFloat(rows) * fallback + CGFloat(max(0, rows - 1)) * spacing)
        return CGSize(width: width, height: height)
    }

    public func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        let rows = rowCount(subviews)
        guard rows > 0 else { return }
        let unitWidth = (bounds.width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
        let unitHeight = (bounds.height - spacing * CGFloat(rows - 1)) / CGFloat(rows)
        var column = 0
        var row = 0
        for subview in subviews {
            let span = min(columns, max(1, subview[UnitSpan.self]))
            if column + span > columns {
                column = 0
                row += 1
            }
            let width = unitWidth * CGFloat(span) + spacing * CGFloat(span - 1)
            let origin = CGPoint(
                x: bounds.minX + CGFloat(column) * (unitWidth + spacing),
                y: bounds.minY + CGFloat(row) * (unitHeight + spacing)
            )
            subview.place(at: origin, proposal: ProposedViewSize(width: width, height: unitHeight))
            column += span
        }
    }

    private func rowCount(_ subviews: Subviews) -> Int {
        var column = 0
        var rows = subviews.isEmpty ? 0 : 1
        for subview in subviews {
            let span = min(columns, max(1, subview[UnitSpan.self]))
            if column + span > columns {
                column = 0
                rows += 1
            }
            column += span
        }
        return rows
    }
}

private struct UnitSpan: LayoutValueKey {
    static let defaultValue = 1
}

extension View {
    /// Makes this control as wide as `columns` units of the enclosing `UnitGrid`.
    public func unitSpan(_ columns: Int) -> some View {
        layoutValue(key: UnitSpan.self, value: columns)
    }
}
