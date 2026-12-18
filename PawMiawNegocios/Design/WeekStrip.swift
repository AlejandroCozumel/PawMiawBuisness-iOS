//
//  WeekStrip.swift
//  PawMiawNegocios
//
//  The days a page moves through, as a week (web `WeekStrip`): the month with its arrows and
//  seven days under it, with a dot on the ones that hold something. Every page that moves
//  between days has it (owner, 30 Nov 2026): always there, in its own card (`WeekCard`),
//  except on Home, where the header's button opens it (`WeekButton`).
//
//  A day is chosen with a tap, or any other from the month's calendar. The arrows or a swipe
//  turn the week and leave the chosen day alone, unless the page shows several days at once
//  (`turnsDay`): then they move it. Weeks count from today: today and the next six, the seven
//  before, and so on; where no day ahead can be opened, they end today (`endsToday`).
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

    /// The first day of the week `day` is in, counted from today (also before it), or up to it.
    static func start(of day: String, today: String, endsToday: Bool = false) -> String {
        let base = endsToday ? shift(today, -6) : today
        guard let first = date(base), let date = date(day) else { return day }
        let days = calendar.dateComponents([.day], from: first, to: date).day ?? 0
        return shift(base, Int((Double(days) / 7).rounded(.down)) * 7)
    }

    /// The days that can be chosen: ten years each way unless the page says otherwise.
    static func limits(_ first: String?, _ last: String?, today: String) -> ClosedRange<String> {
        let first = first ?? shift(today, -3_650), last = last ?? shift(today, 3_650)
        return first...max(first, last)
    }

    static let zone = TimeZone(identifier: "UTC") ?? .gmt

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

enum WeekDots { case visits, stays }

/// The week in its own card, always there: what a page that moves between days has over them.
/// Already inside a box, it has no frame of its own (`framed: false`).
struct WeekCard: View {
    let day: String
    let today: String
    var dots: Set<WeekDots> = []
    var first: String? = nil
    var last: String? = nil
    var endsToday = false
    var turnsDay = false
    var wholeWeek = false
    var framed = true
    let choose: (String) -> Void

    @StateObject private var marks = DayMarks()
    @State private var shownWeek: String?

    var body: some View {
        if framed {
            strip
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 10)
                .cardSurface()
        } else {
            strip
        }
    }

    private var strip: some View {
        WeekStrip(day: day, today: today, marks: marks, shownWeek: $shownWeek, dots: dots, first: first, last: last,
                  endsToday: endsToday, turnsDay: turnsDay, wholeWeek: wholeWeek, choose: choose)
    }
}

/// Shared header week controller: keeps the 7-day strip tucked behind `ModuleHeader`'s calendar
/// button (`tool`) by default on Today, and opens `WeekStrip` in `drawer` starting on Today.
struct HeaderWeek {
    let day: String
    let today: String
    let marks: DayMarks
    let open: Binding<Bool>
    let shownWeek: Binding<String?>
    var dots: Set<WeekDots> = []
    var first: String? = nil
    var last: String? = nil
    var endsToday: Bool = false
    var turnsDay: Bool = false
    var wholeWeek: Bool = false
    let choose: (String) -> Void

    private var away: Bool {
        let limits = WeekDays.limits(first, last, today: today)
        return limits.contains(today) && day != today && !wholeWeek
    }

    @MainActor var button: AnyView {
        AnyView(WeekButton(open: open, away: away))
    }

    @MainActor var strip: AnyView? {
        open.wrappedValue ? AnyView(
            WeekStrip(
                day: day,
                today: today,
                marks: marks,
                shownWeek: shownWeek,
                dots: dots,
                first: first,
                last: last,
                endsToday: endsToday,
                turnsDay: turnsDay,
                wholeWeek: wholeWeek,
                choose: choose
            )
        ) : nil
    }
}

/// The header's round button that opens and closes the week: blue while it is open, or while
/// the day on screen isn't today (with the week closed, that is what says so).
struct WeekButton: View {
    @Binding var open: Bool
    let away: Bool
    @Environment(\.onModuleHero) private var onModuleHero

    var body: some View {
        let on = open || away
        Button {
            withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) { open.toggle() }
        } label: {
            Glyph("calendar-days", size: 16)
                .foregroundStyle(on ? Theme.blue : Theme.inkSoft)
                .frame(width: 36, height: 36)
                .background(on ? AnyShapeStyle(Theme.wash(Theme.blue, 10)) : AnyShapeStyle(Theme.surface), in: Circle())
                .overlay(Circle().strokeBorder(on ? Theme.blue : (onModuleHero ? Theme.heroOutline : Theme.borderSoft), lineWidth: Theme.borderWidth))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(open ? L("Hide the week") : L("Choose another day"))
    }
}

struct WeekStrip: View {
    /// The day chosen (`asked`, where a page reads it before showing it).
    let day: String
    let today: String
    @ObservedObject var marks: DayMarks
    /// The first day of the week on show: the chosen day's until it is turned. The page's,
    /// so the week is the same one when its header is drawn again.
    @Binding var shownWeek: String?
    /// What its dots say: only what the page shows.
    var dots: Set<WeekDots> = [.visits, .stays]
    /// The first and the last day that can be chosen.
    var first: String? = nil
    var last: String? = nil
    var endsToday = false
    /// The arrows move the chosen day with the week: the page shows several days.
    var turnsDay = false
    /// The page shows the whole week: all of it is marked, not one day.
    var wholeWeek = false
    let choose: (String) -> Void

    @EnvironmentObject private var workspace: Workspace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var forward = true
    @State private var picking = false

    private var anchor: String { endsToday ? (last.map { min($0, today) } ?? today) : today }
    private var start: String { shownWeek ?? weekOf(day) }
    private var away: Bool { limits.contains(today) && (start != weekOf(today) || (day != today && !wholeWeek)) }
    private var limits: ClosedRange<String> { WeekDays.limits(first, last, today: today) }

    private func weekOf(_ day: String) -> String {
        if !limits.contains(today) {
            if let first, let last, WeekDays.shift(first, 6) >= last { return first }
            let clamped = min(max(today, limits.lowerBound), limits.upperBound)
            return WeekDays.start(of: day, today: clamped, endsToday: clamped == limits.upperBound && day <= clamped)
        }
        return WeekDays.start(of: day, today: anchor, endsToday: endsToday)
    }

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
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        // A swipe sideways turns the week; the page's own scroll is left alone.
        .simultaneousGesture(
            DragGesture(minimumDistance: 24).onEnded { value in
                let dx = value.translation.width, dy = value.translation.height
                guard abs(dx) > 50, abs(dx) > abs(dy) * 1.5 else { return }
                move(dx < 0 ? 1 : -1)
            }
        )
        // Another day was chosen somewhere else (or the day turned): its week is the one on show.
        .onChange(of: day) { _, new in show(weekOf(new)) }
        // Turned in the day view, then the page shows the whole week: the chosen day's, as its content.
        .onChange(of: turnsDay) { _, turns in if turns { show(weekOf(day)) } }
        // Past midnight (or when a bounded range changes) the weeks count from the new anchor.
        .onChange(of: today) { _, _ in shownWeek = weekOf(day) }
        .onChange(of: first) { _, _ in shownWeek = weekOf(day) }
        .onChange(of: last) { _, _ in shownWeek = weekOf(day) }
        // Kept from the start, so a week never changes without turning.
        .onAppear { if shownWeek == nil { shownWeek = start } }
        .task(id: "\(start)|\(workspace.scopeVersion)") { await readDots() }
        .onReceive(NotificationCenter.default.publisher(for: .pawMiawDataChanged)) { _ in
            Task { await readDots() }
        }
    }

    private func readDots() async {
        if !dots.isEmpty { await marks.load(around: start, workspace) }
    }

    // MARK: The month and its arrows

    private var header: some View {
        HStack(spacing: 4) {
            month
            Spacer(minLength: 8)
            if away {
                PMButton(L("Today"), variant: .link, size: .slim) {
                    show(weekOf(today))
                    if day != today { choose(today) }
                }
                .accessibilityHint(L("Back to today"))
            }
            arrow("chevron-left", L("Previous week"), on: canMove(-1)) { move(-1) }
            arrow("chevron-right", L("Next week"), on: canMove(1)) { move(1) }
        }
        .frame(minHeight: 44)
    }

    /// The month opens the calendar, to go straight to any day.
    private var month: some View {
        let from = WeekDays.date(limits.lowerBound) ?? .distantPast, to = WeekDays.date(limits.upperBound) ?? .distantFuture
        let chosen = Binding<Date>(
            get: { min(max(WeekDays.date(day) ?? Date(), from), to) },
            set: { date in
                let key = WeekDays.key(date)
                guard key != day, limits.contains(key) else { return }
                picking = false
                choose(key)
            }
        )
        return Button { picking = true } label: {
            HStack(spacing: 6) {
                Text(WeekDays.months(ofWeek: start, today: today))
                    .font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Glyph("chevron-down", size: 14).foregroundStyle(Theme.inkSoft)
            }
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isHeader)
        .accessibilityHint(L("Choose another day"))
        .popover(isPresented: $picking) {
            DatePicker("", selection: chosen, in: from...max(from, to), displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Theme.blue)
                .environment(\.timeZone, WeekDays.zone)
                .environment(\.locale, .app)
                .frame(width: 320)
                .padding(12)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(Theme.surface)
        }
    }

    private func arrow(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Glyph(icon, size: 16).foregroundStyle(Theme.blue)
                .frame(width: 34, height: 34)
                .background(Theme.wash(Theme.blue, 10), in: Circle())
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!on)
        .opacity(on ? 1 : 0.35)
        .accessibilityLabel(label)
    }

    // MARK: The seven days

    private var week: some View {
        HStack(spacing: 4) {
            ForEach(0..<7, id: \.self) { index in tile(WeekDays.shift(start, index)) }
        }
        .background {
            if wholeWeek, start == weekOf(day) {
                RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).fill(Theme.wash(Theme.blue, 10))
            }
        }
    }

    private func tile(_ key: String) -> some View {
        let mark = marks.byDay[key]
        let visits = dots.contains(.visits) && (mark?.visits ?? 0) > 0, stays = dots.contains(.stays) && (mark?.stays ?? 0) > 0
        let chosen = key == day && !wholeWeek, isToday = key == today
        let can = limits.contains(key)
        let ink = chosen ? Theme.onBlue : (visits || stays || isToday ? Theme.inkStrong : Theme.inkSoft)
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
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
            .overlay { shape.strokeBorder(isToday && !chosen ? Theme.blue : .clear, lineWidth: Theme.borderWidth) }
            .contentShape(shape)
            .animation(.easeOut(duration: 0.2), value: chosen)
        }
        .buttonStyle(.plain)
        .disabled(!can)
        .opacity(can ? 1 : 0.35)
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
        if dots.contains(.visits), let visits = mark.visits { parts.append(visits == 0 ? L("No visits") : LP(visits, "%d visit", "%d visits")) }
        if dots.contains(.stays), let stays = mark.stays, stays > 0 { parts.append(LP(stays, "%d stay arriving or leaving", "%d stays arriving or leaving")) }
        return parts.joined(separator: ", ")
    }

    // MARK: Turning

    private var turn: AnyTransition {
        if reduceMotion { return .opacity }
        let comes: Edge = forward ? .trailing : .leading, goes: Edge = forward ? .leading : .trailing
        return .asymmetric(insertion: .move(edge: comes).combined(with: .opacity), removal: .move(edge: goes).combined(with: .opacity))
    }

    /// Whether the week on that side holds a day that can be opened.
    private func canMove(_ weeks: Int) -> Bool {
        let next = WeekDays.shift(start, weeks * 7)
        return WeekDays.shift(next, 6) >= limits.lowerBound && next <= limits.upperBound
    }

    private func move(_ weeks: Int) {
        guard canMove(weeks) else { return }
        if turnsDay {
            // Its week follows the day (`onChange`).
            choose(min(max(WeekDays.shift(day, weeks * 7), limits.lowerBound), limits.upperBound))
        } else {
            show(WeekDays.shift(start, weeks * 7))
        }
    }

    private func show(_ week: String) {
        guard week != start else { return }
        // Said first, so the week that leaves goes the same way.
        forward = week > start
        Task { withAnimation(.smooth(duration: 0.35)) { shownWeek = week } }
    }
}
