//
//  FlowLayout.swift
//  PawMiawNegocios
//
//  Chips, pills and tags that wrap onto the next line when the row is full.
//  The one wrapping layout of the app: `FlowLayout(spacing: 6) { … }`.
//

import SwiftUI

struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    /// Space between lines; the same as `spacing` unless given.
    var lineSpacing: CGFloat? = nil
    /// Each line in the middle: buttons under a centred message (an `EmptyState`'s).
    var centered = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0 && x + size.width > width {
                y += line + (lineSpacing ?? spacing)
                x = 0
                line = 0
            }
            x += size.width + spacing
            line = max(line, size.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + line)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var line: [(view: LayoutSubview, size: CGSize)] = []
        var width: CGFloat = 0, y = bounds.minY

        func placeLine() {
            var x = bounds.minX + (centered ? max(0, (bounds.width - width) / 2) : 0)
            for item in line {
                item.view.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: item.size.width, height: item.size.height))
                x += item.size.width + spacing
            }
        }

        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, bounds.width)
            if !line.isEmpty && width + spacing + size.width > bounds.width {
                placeLine()
                y += (line.map(\.size.height).max() ?? 0) + (lineSpacing ?? spacing)
                line = []
                width = 0
            }
            width += (line.isEmpty ? 0 : spacing) + size.width
            line.append((view, size))
        }
        placeLine()
    }
}
