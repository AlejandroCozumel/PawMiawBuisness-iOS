//
//  BesideLayout.swift
//  PawMiawNegocios
//
//  A page's work and its side cards: beside each other where there is room, one under the other on
//  a phone. One layout for both, not an `if`: when a folding phone opens or closes (or an iPad's
//  window changes) the cards only move, so what is being written in them isn't lost.
//

import SwiftUI

/// Give it two views, the work first and the side cards second.
struct BesideLayout: Layout {
    /// Beside each other; else one under the other.
    let beside: Bool
    /// The side cards' width where they are beside the work, which takes the rest.
    let side: CGFloat
    /// The part of a wider page they may grow to (0.33 is a third); 0 keeps `side`.
    var share: CGFloat = 0
    /// The side cards on the left.
    var sideFirst = false
    /// Where one goes under the other, the side cards on top.
    var sideOnTop = false
    var spacing: CGFloat = 16

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: side * 2 + spacing, height: 0)).width
        let heights = heights(width, subviews)
        if beside { return CGSize(width: width, height: heights.max() ?? 0) }
        let shown = heights.filter { $0 > 0 }
        return CGSize(width: width, height: shown.reduce(0, +) + spacing * CGFloat(max(0, shown.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let main = subviews[0], cards = subviews[1]
        let mainSize = ProposedViewSize(width: mainWidth(bounds.width), height: nil)
        let cardsSize = ProposedViewSize(width: beside ? cardsWidth(bounds.width) : bounds.width, height: nil)
        if beside {
            main.place(at: CGPoint(x: bounds.minX + (sideFirst ? cardsWidth(bounds.width) + spacing : 0), y: bounds.minY), proposal: mainSize)
            cards.place(at: CGPoint(x: sideFirst ? bounds.minX : bounds.maxX - cardsWidth(bounds.width), y: bounds.minY), proposal: cardsSize)
            return
        }
        let heights = heights(bounds.width, subviews)
        let first = sideOnTop ? heights[1] : heights[0]
        let under = bounds.minY + first + (first > 0 ? spacing : 0)
        main.place(at: CGPoint(x: bounds.minX, y: sideOnTop ? under : bounds.minY), proposal: mainSize)
        cards.place(at: CGPoint(x: bounds.minX, y: sideOnTop ? bounds.minY : under), proposal: cardsSize)
    }

    private func mainWidth(_ width: CGFloat) -> CGFloat { beside ? max(0, width - cardsWidth(width) - spacing) : width }

    private func cardsWidth(_ width: CGFloat) -> CGFloat { max(side, (width * share).rounded()) }

    private func heights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        subviews.enumerated().map { index, view in
            view.sizeThatFits(ProposedViewSize(width: index == 0 ? mainWidth(width) : beside ? cardsWidth(width) : width, height: nil)).height
        }
    }
}

/// Cards or fields in equal columns, as many as fit at `minimum`, that always fill the row: two or
/// three of them share the whole width, where an adaptive `LazyVGrid` leaves its unused columns
/// empty. Four that don't fit in one row are two and two. For a handful: it draws them all at once.
struct FilledGrid: Layout {
    /// The narrowest a column gets; `.infinity` for a single one.
    let minimum: CGFloat
    var spacing: CGFloat = 12
    /// Every one as tall as the tallest of its row (tiles with an edge).
    var fills = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 0)).width
        let rows = rowHeights(width, subviews)
        return CGSize(width: width, height: rows.reduce(0, +) + spacing * CGFloat(max(0, rows.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let count = columns(bounds.width, subviews.count), column = columnWidth(bounds.width, count)
        var y = bounds.minY
        for (row, height) in rowHeights(bounds.width, subviews).enumerated() {
            for index in (row * count)..<min((row + 1) * count, subviews.count) {
                let x = bounds.minX + CGFloat(index - row * count) * (column + spacing)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: column, height: fills ? height : nil))
            }
            y += height + spacing
        }
    }

    private func columns(_ width: CGFloat, _ items: Int) -> Int {
        guard items > 0, minimum.isFinite else { return 1 }
        // Asked how wide it could get (a page laid in columns asks): one row of them all.
        guard width.isFinite else { return items }
        let fit = max(1, Int((width + spacing) / (minimum + spacing)))
        let rows = (items + fit - 1) / fit
        return (items + rows - 1) / rows
    }

    private func columnWidth(_ width: CGFloat, _ count: Int) -> CGFloat {
        max(0, (width - spacing * CGFloat(count - 1)) / CGFloat(count))
    }

    private func rowHeights(_ width: CGFloat, _ subviews: Subviews) -> [CGFloat] {
        let count = columns(width, subviews.count), column = columnWidth(width, count)
        return stride(from: 0, to: subviews.count, by: count).map { start in
            subviews[start..<min(start + count, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
        }
    }
}
