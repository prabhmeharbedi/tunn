import SwiftUI

/// Places words left to right and wraps them to the available width.
struct FlowWordLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 6
    var alignment: HorizontalAlignment = .leading

    /// Adding widths up in a different order can differ by a tiny fraction. Without this allowance, a line that was
    /// measured as one row could be drawn as two, with the second on top of the next line.
    private static let roundingAllowance: CGFloat = 0.5

    /// The word positions in each row, and each row's width.
    static func rows(widths: [CGFloat], spacing: CGFloat, maxWidth: CGFloat) -> [(range: Range<Int>, width: CGFloat)] {
        var rows: [(range: Range<Int>, width: CGFloat)] = []
        var start = 0
        var width: CGFloat = 0
        for (index, word) in widths.enumerated() {
            let extended = index == start ? word : width + spacing + word
            if index > start, extended > maxWidth + roundingAllowance {
                rows.append((start..<index, width))
                start = index
                width = word
            } else {
                width = extended
            }
        }
        if start < widths.count { rows.append((start..<widths.count, width)) }
        return rows
    }

    /// Word sizes are measured once and kept until the words change.
    struct Cache {
        var sizes: [CGSize]
        var measured: (width: CGFloat, limit: CGFloat)?
    }

    func makeCache(subviews: Subviews) -> Cache { Cache(sizes: subviews.map { $0.sizeThatFits(.unspecified) }) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let limit = proposal.width ?? .infinity
        let rows = Self.rows(widths: cache.sizes.map(\.width), spacing: spacing, maxWidth: limit)
        let heights = rows.map { row in cache.sizes[row.range].map(\.height).max() ?? 0 }
        let widest = rows.map(\.width).max() ?? 0
        let width = alignment == .center && limit.isFinite ? max(widest, limit) : widest
        cache.measured = (width, limit)
        return CGSize(width: width, height: heights.reduce(0, +) + CGFloat(max(0, rows.count - 1)) * lineSpacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        // Wrap at the width the height was worked out for, so the rows are the same ones.
        let limit = cache.measured.flatMap { abs($0.width - bounds.width) < 1 ? $0.limit : nil } ?? bounds.width
        var y = bounds.minY
        for row in Self.rows(widths: cache.sizes.map(\.width), spacing: spacing, maxWidth: limit) {
            let height = cache.sizes[row.range].map(\.height).max() ?? 0
            var x: CGFloat
            switch alignment {
            case .center: x = bounds.minX + max(0, (bounds.width - row.width) / 2)
            case .trailing: x = bounds.maxX - row.width
            default: x = bounds.minX
            }
            for index in row.range {
                let size = cache.sizes[index]
                subviews[index].place(at: CGPoint(x: x, y: y + (height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += height + lineSpacing
        }
    }
}
