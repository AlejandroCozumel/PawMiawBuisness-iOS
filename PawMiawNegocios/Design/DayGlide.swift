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
        modifier(DayGlide(shown: shown, asked: asked, parts: false))
    }

    /// The same, where something inside has to stay still (Home's week, in the header it changes):
    /// nothing moves here, only the parts inside that say `movesWithDay()`.
    func glidesBetweenDaysInParts(shown: String, asked: String) -> some View {
        modifier(DayGlide(shown: shown, asked: asked, parts: true))
    }

    /// A part of a page under `glidesBetweenDaysInParts`. Anywhere else it does nothing.
    func movesWithDay() -> some View {
        modifier(DayGlidePart())
    }
}

enum DayGlideTiming {
    /// How long the day on screen takes to fade. A day that needs no reading waits this long
    /// before it is shown, or it would cut in.
    static let leaving: TimeInterval = 0.16
}

/// Where the day's content is on its way in or out.
private struct DayMove: Equatable {
    var opacity: Double = 1
    var offset: CGFloat = 0
    var animation: Animation? = nil
    var waiting = false
}

private struct DayMoveKey: EnvironmentKey { static let defaultValue = DayMove() }

private extension EnvironmentValues {
    var dayMove: DayMove {
        get { self[DayMoveKey.self] }
        set { self[DayMoveKey.self] = newValue }
    }
}

private struct DayMoved: ViewModifier {
    let move: DayMove

    func body(content: Content) -> some View {
        content
            // It moves only this layer: what is inside changes at once, as it did.
            .animation(move.animation) { $0.opacity(move.opacity).offset(x: move.offset) }
            // A tap meant for the day that is coming never lands on the one that is leaving.
            .allowsHitTesting(!move.waiting)
    }
}

private struct DayGlidePart: ViewModifier {
    @Environment(\.dayMove) private var move

    func body(content: Content) -> some View { content.modifier(DayMoved(move: move)) }
}

private struct DayGlide: ViewModifier {
    let shown: String
    let asked: String
    let parts: Bool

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

    @ViewBuilder
    private func moved(_ content: Content) -> some View {
        let move = DayMove(opacity: side != 0 || waiting ? 0.4 : 1, offset: offset, animation: animation, waiting: waiting)
        if parts { content.environment(\.dayMove, move) } else { content.modifier(DayMoved(move: move)) }
    }

    func body(content: Content) -> some View {
        moved(content)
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
