//
//  WeekStrip.swift
//  PawMiawNegocios
//
//  The days a page moves through, as a week (web `WeekStrip`): the month with its arrows
//  and seven days under it, with a dot on the ones that hold something. A day is chosen
//  with a tap; the arrows or a swipe turn the week and leave the chosen day alone. Weeks
//  count from today: today and the next six, the seven before, and so on.
//

import SwiftUI

/// What a day holds, for its dots. Nil where it isn't known (or isn't this person's to see).
struct DayMark: Decodable, Equatable {
    let date: String
    let visits: Int?
    let stays: Int?
}

/// The dots of the weeks seen so far (`GET /provider-day-marks`: counts only, by the rules
/// of each day's own page). Without them (no signal, an older server) the strip still works.
@MainActor
final class DayMarks: ObservableObject {
    @Published private(set) var byDay: [String: DayMark] = [:]
    private var scope = ""
    /// Each reading's turn, and the last one that answered (one only asked for may never).
    private var asking = 0
    private var answered = 0

    private struct Answer: Decodable { let days: [DayMark] }

    /// The week from `start`, with the ones beside it: their dots are there when it turns.
    func load(around start: String, _ workspace: Workspace) async {
        let wanted = "\(workspace.current?.clinicId ?? "")|\(workspace.locationId ?? "")"
        if wanted != scope {
            // Another place's dots are never shown as this one's.
            scope = wanted
            byDay = [:]
        }
        asking += 1
        let turn = asking
        let answer: Answer? = try? await API.get("/provider-day-marks", query: ["from": WeekDays.shift(start, -7), "days": "21", "locationId": workspace.locationId])
        guard let answer, turn > answered, wanted == scope else { return }
        answered = turn
        for mark in answer.days where byDay[mark.date] != mark { byDay[mark.date] = mark }
    }
}

/// Plain calendar days ("2026-11-30"): no clock and no time zone to move them.
enum WeekDays {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }()

    static func date(_ key: String) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard key.count == 10, parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }

    static func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func shift(_ key: String, _ days: Int) -> String {
        guard let date = date(key), let moved = calendar.date(byAdding: .day, value: days, to: date) else { return key }
        return self.key(moved)
    }

    /// The first day of the week `day` is in, counted from today (also before it).
    static func start(of day: String, today: String) -> String {
        guard let first = date(today), let date = date(day) else { return day }
        let days = calendar.dateComponents([.day], from: first, to: date).day ?? 0
        return shift(today, Int((Double(days) / 7).rounded(.down)) * 7)
    }

    static func text(_ key: String, _ template: String) -> String {
        guard let date = date(key) else { return key }
        let formatter = DateFormatter()
        formatter.locale = .app
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Noviembre", or "Nov – Dic" for a week in both; with the year when it isn't this one.
    static func months(ofWeek start: String, today: String) -> String {
        let end = shift(start, 6)
        let year = end.prefix(4) == today.prefix(4) && start.prefix(4) == today.prefix(4) ? "" : " \(end.prefix(4))"
        if start.prefix(7) == end.prefix(7) { return text(start, "LLLL") + year }
        func short(_ day: String) -> String { text(day, "LLL").replacingOccurrences(of: ".", with: "") }
        return "\(short(start)) – \(short(end))" + year
    }
}

struct WeekStrip: View {
    /// The day chosen (`asked`, where a page reads it before showing it).
    let day: String
    let today: String
    @ObservedObject var marks: DayMarks
    let choose: (String) -> Void

    @EnvironmentObject private var workspace: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The first day of the week on show: the chosen day's until it is turned.
    @State private var shownWeek: String?
    @State private var forward = true

    private var start: String { shownWeek ?? WeekDays.start(of: day, today: today) }
    private var away: Bool { day != today || start != today }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            ZStack(alignment: .top) {
                week
                    .id(start)
                    .transition(turn)
            }
            .frame(maxWidth: .infinity)
            .clipped()
        }
        .padding(.horizontal, 10)
        .padding(.top, 6)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        // A swipe sideways turns the week; the page's own scroll is left alone.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) > 50, abs(dx) > abs(dy) * 1.5 else { return }
                move(dx < 0 ? 1 : -1)
            }
        )
        // Another day was chosen somewhere else (or the day turned): its week is the one on show.
        .onChange(of: day) { _, new in show(WeekDays.start(of: new, today: today)) }
        // Past midnight the weeks count from the new day.
        .onChange(of: today) { _, new in shownWeek = WeekDays.start(of: day, today: new) }
        // Kept from the start, so a week never changes without turning.
        .onAppear { if shownWeek == nil { shownWeek = start } }
        .task(id: "\(start)|\(workspace.scopeVersion)") { await marks.load(around: start, workspace) }
        .onReceive(NotificationCenter.default.publisher(for: .pawMiawDataChanged)) { _ in
            Task { await marks.load(around: start, workspace) }
        }
    }

    // MARK: The month and its arrows

    private var header: some View {
        HStack(spacing: 4) {
            Text(WeekDays.months(ofWeek: start, today: today))
                .font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                .lineLimit(1).minimumScaleFactor(0.8)
                .padding(.leading, 6)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if away {
                PMButton(L("Today"), variant: .link, size: .slim) {
                    show(today)
                    if day != today { choose(today) }
                }
                .accessibilityHint(L("Back to today"))
            }
            arrow("chevron-left", L("Previous week")) { move(-1) }
            arrow("chevron-right", L("Next week")) { move(1) }
        }
        .frame(minHeight: 44)
    }

    private func arrow(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(icon, size: 16).foregroundStyle(Theme.blue)
                .frame(width: 34, height: 34)
                .background(Theme.wash(Theme.blue, 10), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    // MARK: The seven days

    private var week: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in tile(WeekDays.shift(start, index)) }
        }
    }

    private func tile(_ key: String) -> some View {
        let mark = marks.byDay[key]
        let visits = (mark?.visits ?? 0) > 0, stays = (mark?.stays ?? 0) > 0
        let chosen = key == day, isToday = key == today
        let ink = chosen ? Theme.onBlue : (visits || stays || isToday ? Theme.inkStrong : Theme.inkSoft)
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button { choose(key) } label: {
            VStack(spacing: 3) {
                Text(isToday ? L("Today") : WeekDays.text(key, "EEE").replacingOccurrences(of: ".", with: ""))
                    .font(Theme.text(12, weight: .bold))
                    .foregroundStyle(chosen ? Theme.onBlue : isToday ? Theme.blue : Theme.inkSoft)
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(String(Int(key.suffix(2)) ?? 0))
                    .font(.brandHeading(19, relativeTo: .headline)).monospacedDigit()
                    .foregroundStyle(ink)
                HStack(spacing: 3) {
                    if visits { dot(chosen ? Theme.onBlue : Theme.blue) }
                    if stays { dot(Theme.mango) }
                }
                .frame(height: 6)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(chosen ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Color.clear), in: shape)
            .overlay { shape.strokeBorder(isToday && !chosen ? Theme.blue : .clear, lineWidth: 1.5) }
            .contentShape(shape)
            .animation(.easeOut(duration: 0.2), value: chosen)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((isToday ? "\(L("Today")), " : "") + WeekDays.text(key, "EEEEdMMMM"))
        .accessibilityValue(spoken(mark))
        .accessibilityAddTraits(chosen ? [.isButton, .isSelected] : .isButton)
    }

    private func dot(_ color: Color) -> some View {
        Circle().fill(color).frame(width: 6, height: 6)
    }

    /// What the dots say, for whoever doesn't see them; nothing where it isn't known.
    private func spoken(_ mark: DayMark?) -> String {
        guard let mark else { return "" }
        var parts: [String] = []
        if let visits = mark.visits { parts.append(visits == 0 ? L("No visits") : LP(visits, "%d visit", "%d visits")) }
        if let stays = mark.stays, stays > 0 { parts.append(LP(stays, "%d stay arriving or leaving", "%d stays arriving or leaving")) }
        return parts.joined(separator: ", ")
    }

    // MARK: Turning

    private var turn: AnyTransition {
        if reduceMotion { return .opacity }
        let comes: Edge = forward ? .trailing : .leading, goes: Edge = forward ? .leading : .trailing
        return .asymmetric(insertion: .move(edge: comes).combined(with: .opacity), removal: .move(edge: goes).combined(with: .opacity))
    }

    private func move(_ weeks: Int) {
        let next = WeekDays.shift(start, weeks * 7)
        // As far as each day can be opened (a year either way).
        guard next >= WeekDays.shift(today, -371), next <= WeekDays.shift(today, 371) else { return }
        show(next)
    }

    private func show(_ week: String) {
        guard week != start else { return }
        // Said first, so the week that leaves goes the same way.
        forward = week > start
        Task { withAnimation(.smooth(duration: 0.35)) { shownWeek = week } }
    }
}
