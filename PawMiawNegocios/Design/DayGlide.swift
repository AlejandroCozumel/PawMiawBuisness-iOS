//
//  DayGlide.swift
//  PawMiawNegocios
//
//  Moving between days (or weeks), the same on every page: the day on screen stays and
//  fades a little while the next one is read, and the next one glides in from its side
//  once it is there: a later day from the right, an earlier one from the left. It starts
//  as faded as the other was left, so nothing is ever empty or blinks, and no spinner
//  stands in between.
//

import SwiftUI

extension View {
    /// Put it on what a day shows, never on the arrows that change it (they answer at once).
    /// - Parameters:
    ///   - shown: the day whose content is on screen ("2026-11-30"; a week's first day).
    ///   - asked: the day chosen. Until `shown` is that one, it is still being read: a page
    ///     that could not read it must show its error as that day, or go back to `shown`.
    func glidesBetweenDays(shown: String, asked: String) -> some View {
        modifier(DayGlide(shown: shown, asked: asked))
    }
}

enum DayGlideTiming {
    /// How long the day on screen takes to fade. A day that needs no reading waits this long
    /// before it is shown, or it would cut in.
    static let leaving: TimeInterval = 0.16
}

private struct DayGlide: ViewModifier {
    let shown: String
    let asked: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Where the new day waits before it glides in: 1 right, -1 left, 0 in its place.
    @State private var side: CGFloat = 0
    @State private var entering: Task<Void, Never>?

    private var waiting: Bool { shown != asked }

    private var offset: CGFloat {
        if reduceMotion { return 0 }
        if side != 0 { return side * 44 }
        return waiting ? (asked > shown ? -12 : 12) : 0
    }

    /// Placed at its side in one go, and moved from there.
    private var animation: Animation? {
        if side != 0 { return nil }
        if waiting { return .easeOut(duration: DayGlideTiming.leaving) }
        return reduceMotion ? .easeOut(duration: 0.25) : .smooth(duration: 0.42)
    }

    func body(content: Content) -> some View {
        content
            // It moves only this layer: what is inside changes at once, as it did.
            .animation(animation) {
                $0.opacity(side != 0 || waiting ? 0.4 : 1)
                    .offset(x: offset)
            }
            // A tap meant for the day that is coming never lands on the one that is leaving.
            .allowsHitTesting(!waiting)
            .onChange(of: shown) { old, new in
                // The first day to arrive isn't a move.
                guard !old.isEmpty, !new.isEmpty else { return }
                side = new > old ? 1 : -1
                entering?.cancel()
                entering = Task {
                    // It is drawn at its side first (two frames), or it would not come from there.
                    try? await Task.sleep(for: .milliseconds(34))
                    guard !Task.isCancelled else { return }
                    side = 0
                }
            }
            .onDisappear {
                // Never left out of sight.
                entering?.cancel()
                side = 0
            }
    }
}
