//
//  DayPicker.swift
//  PawMiawNegocios
//
//  What opens from a date or a time field (web date-picker-field.tsx,
//  date-range-field.tsx, time-select.tsx, pickers.css). It opens outside the
//  form, so it has its own colour: butter, the "when" of every form. A popover
//  on an iPad, a sheet on an iPhone.
//
//  - `DayPicker`: the day pop-up — the chosen day in full on a butter band, the
//    month calendar, Today / Tomorrow (when they can be chosen; never for a day
//    that has already happened), and Clear on an optional day.
//  - `DateRangeField`: two days chosen together (a stay's arrival and leaving):
//    both ends as tiles, one calendar, tap the start then the end, the days
//    between shaded.
//  - `TimePicker`: the times of a day by part of it (Before dawn, Morning,
//    Afternoon, Evening, sticky), four to a row, the chosen one filled.
//

import SwiftUI

/// "yyyy-MM-dd" ↔ a Date at noon UTC, read without a time zone shift.
enum DayKeys {
    static let utc = TimeZone(identifier: "UTC")!
    static func date(_ day: String?) -> Date? {
        guard let day = day?.nonEmpty else { return nil }
        return DateText.dayFormatter(utc).date(from: String(day.prefix(10))).map { $0.addingTimeInterval(12 * 3600) }
    }
    static func key(_ date: Date) -> String { DateText.dayFormatter(utc).string(from: date) }
    static var today: String { DateText.dayKey() }
    static func adding(_ days: Int, to day: String) -> String {
        guard let date = date(day) else { return day }
        return key(date.addingTimeInterval(Double(days) * 86_400))
    }
    static func between(_ start: String, _ end: String) -> Int? {
        guard let from = date(start), let to = date(end) else { return nil }
        return Int(((to.timeIntervalSince(from)) / 86_400).rounded())
    }

    private static func format(_ day: String, _ template: String) -> String {
        guard let date = date(day) else { return day }
        let f = DateFormatter()
        f.locale = .app
        f.timeZone = utc
        f.setLocalizedDateFormatFromTemplate(template)
        let text = f.string(from: date)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    /// "Martes, 1 de diciembre de 2026" (the pop-up's band).
    static func full(_ day: String) -> String { format(day, "EEEEdMMMMyyyy") }
    /// "1 dic 2026" (a field's value).
    static func short(_ day: String) -> String { format(day, "dMMMyyyy") }
    /// "Mar 1 dic" (a range's ends).
    static func withWeekday(_ day: String) -> String { format(day, "EEEdMMM") }
}

/// A field opened by a tap anywhere on its tile (a calendar, the times, a list of countries).
private struct OpensOnTileTap: ViewModifier {
    let action: () -> Void
    @Environment(\.formTileFocusRequest) private var request

    func body(content: Content) -> some View {
        content.onChange(of: request) { _, _ in action() }
    }
}

extension View {
    /// Runs `action` when the `FormField` tile around this control is tapped outside it.
    func opensOnTileTap(_ action: @escaping () -> Void) -> some View {
        modifier(OpensOnTileTap(action: action))
    }

    /// A pop-up of the date and time fields: a popover on an iPad, a sheet that fits it on an iPhone.
    func pickerPopover<Content: View>(isPresented: Binding<Bool>, height: CGFloat, @ViewBuilder content: @escaping () -> Content) -> some View {
        popover(isPresented: isPresented, arrowEdge: .bottom) {
            content()
                .presentationCompactAdaptation(.sheet)
                .presentationDetents([.height(height), .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(Theme.surface)
        }
    }
}

/// The top of a pop-up: what is being chosen and Cancel, as every drawer's.
private struct PickerHead: View {
    let text: String
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        // The system's handle: only the sheet has one, not the iPad's popover.
        DrawerHead(title: text, showsHandle: false) { dismiss() }.padding(.top, 10)
    }
}

// MARK: - One day

/// The day pop-up's content (web `DatePickerField`'s popover). Days are "yyyy-MM-dd"; `onPick("")` clears.
struct DayPicker: View {
    let day: String
    var min: String? = nil
    var max: String? = nil
    /// A day that has already happened (a birthday): nothing after today, no shortcuts.
    var pastOnly: Bool = false
    /// Offers Clear while there is a day.
    var clearable: Bool = false
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var draft = Date()

    private var latest: String? {
        guard pastOnly else { return max }
        return max.map { Swift.min($0, DayKeys.today) } ?? DayKeys.today
    }

    private func allowed(_ key: String) -> Bool {
        (min.map { key >= $0 } ?? true) && (latest.map { key <= $0 } ?? true)
    }

    private var shortcuts: [(name: String, day: String)] {
        guard !pastOnly else { return [] }
        let today = DayKeys.today
        return [(L("Today"), today), (L("Tomorrow"), DayKeys.adding(1, to: today))].filter { allowed($0.day) }
    }

    var body: some View {
        let lower = min.flatMap { DayKeys.date($0) } ?? .distantPast
        let upper = Swift.max(lower, latest.flatMap { DayKeys.date($0) } ?? .distantFuture)
        VStack(spacing: 0) {
            PickerHead(text: day.isEmpty ? L("Choose a day") : DayKeys.full(day))
            DatePicker("", selection: $draft, in: lower...upper, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(Theme.blue)
                .environment(\.timeZone, DayKeys.utc)
                .environment(\.locale, .app)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity)
            if !shortcuts.isEmpty || (clearable && !day.isEmpty) {
                VStack(spacing: 0) {
                    StitchedDivider()
                    HStack(spacing: 8) {
                        ForEach(shortcuts, id: \.day) { shortcut in
                            PMButton(shortcut.name, variant: .outline, size: .small) { pick(shortcut.day) }
                        }
                        Spacer(minLength: 0)
                        if clearable && !day.isEmpty {
                            PMButton(L("Clear date"), variant: .ghost, size: .small) { pick("") }
                        }
                    }
                    .padding(12)
                }
            }
        }
        .frame(minWidth: 320)
        .background(Theme.surface)
        .onAppear {
            let start = DayKeys.date(day) ?? DayKeys.date(DayKeys.today) ?? Date()
            draft = Swift.min(Swift.max(start, lower), upper)
        }
        .onChange(of: draft) { _, value in
            let key = DayKeys.key(value)
            if key != day { pick(key) }
        }
    }

    private func pick(_ key: String) {
        onPick(key)
        dismiss()
    }
}

// MARK: - Two days

/// Two days chosen together (web `DateRangeField` with `tiles`): each end a tile on the form's
/// grid with its mark, the length ("2 nights") on the end; one calendar opens, tap the start then
/// the end, the days between shaded aqua. The form only hears about a finished range.
struct DateRangeField: View {
    @Binding var start: String
    @Binding var end: String
    let startLabel: String
    let endLabel: String
    /// "2 noches", from the days between the ends.
    var lengthLabel: ((Int) -> String)? = nil
    /// One day (daycare): the start alone.
    var single: Bool = false
    /// Days the end must be after the start (1 = at least a night; 0 = the same day allowed).
    var minLength: Int = 1
    var min: String? = nil
    var key: String? = nil
    var form: FormState? = nil

    @State private var open = false
    @Environment(\.formHue) private var blockHue

    init(start: Binding<String>, end: Binding<String>, startLabel: String, endLabel: String, lengthLabel: ((Int) -> String)? = nil,
         single: Bool = false, minLength: Int = 1, min: String? = nil, key: String? = nil, form: FormState? = nil) {
        self._start = start
        self._end = end
        self.startLabel = startLabel
        self.endLabel = endLabel
        self.lengthLabel = lengthLabel
        self.single = single
        self.minLength = minLength
        self.min = min
        self.key = key
        self.form = form
    }

    private var error: String? { key.flatMap { form?.error($0) } }
    private var hue: Hue { blockHue ?? .butter }
    private var length: Int? { single ? nil : DayKeys.between(start, end) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { open = true } label: {
                FormGrid {
                    endTile(icon: "calendar-days", label: startLabel,
                        value: start.isEmpty ? (single ? L("Choose the day") : L("Add date")) : DayKeys.withWeekday(start), empty: start.isEmpty, length: nil)
                    if !single {
                        endTile(icon: "calendar-check", label: endLabel, value: end.isEmpty ? L("Add date") : DayKeys.withWeekday(end), empty: end.isEmpty,
                            length: length.flatMap { days in lengthLabel?(days) })
                    }
                }
            }
            .buttonStyle(.plain)
            if let error { FieldError(error) }
        }
        .id(key ?? startLabel)
        .pickerPopover(isPresented: $open, height: 560) {
            RangePicker(start: start, end: end, startLabel: startLabel, endLabel: endLabel, single: single, minLength: minLength, min: min) { from, to in
                start = from
                end = to
                if let key { form?.clear(key) }
            }
        }
    }

    private func endTile(icon: String, label: String, value: String, empty: Bool, length: String?) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        return HStack(spacing: 12) {
            FormMark(icon, hue: hue)
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft).lineLimit(1)
                Text(value).font(Theme.text(15.2, weight: .bold)).foregroundStyle(empty ? Theme.inkSoft : Theme.inkStrong).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let length {
                Text(length).font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(Theme.wash(Hue.butter.color, 38), in: Capsule())
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(Theme.inputFill, in: shape)
        .overlay(shape.strokeBorder(error != nil ? Theme.destructive : (open ? Theme.blue : Theme.borderSoft), lineWidth: Theme.borderWidth))
        .contentShape(shape)
    }
}

/// The range's calendar: one month (two on an iPad), the chosen stretch shaded.
private struct RangePicker: View {
    let start: String
    let end: String
    let startLabel: String
    let endLabel: String
    let single: Bool
    let minLength: Int
    let min: String?
    let onPick: (String, String) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var draftStart = ""
    @State private var month = ""

    private var choosingEnd: Bool { !single && !draftStart.isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            if !single {
                PickerHead(text: choosingEnd ? LF("Now choose %@", endLabel.lowercased()) : LF("Pick %@", startLabel.lowercased()))
            }
            HStack(alignment: .top, spacing: 16) {
                MonthGrid(month: month, onMonth: { month = $0 }, showsArrows: true, cell: cell)
                if sizeClass == .regular && !single {
                    MonthGrid(month: RangePickerMonth.add(month, 1), onMonth: { month = RangePickerMonth.add($0, -1) }, showsArrows: false, cell: cell)
                }
            }
            .padding(12)
            if choosingEnd {
                VStack(spacing: 0) {
                    StitchedDivider()
                    HStack {
                        PMButton(L("Start over"), variant: .link, size: .slim) { draftStart = "" }
                        Spacer()
                    }
                    .padding(12)
                }
            }
        }
        .background(Theme.surface)
        .onAppear {
            draftStart = ""
            month = String((start.nonEmpty ?? min ?? DayKeys.today).prefix(7))
        }
    }

    private func blocked(_ day: String) -> Bool {
        if let min, day < min { return true }
        if choosingEnd, let gap = DayKeys.between(draftStart, day), gap > 0, gap < minLength { return true }
        return false
    }

    @ViewBuilder
    private func cell(_ day: String) -> some View {
        let from = choosingEnd ? draftStart : start
        let to = choosingEnd ? "" : (single ? start : end)
        let isEnd = day == from || (!to.isEmpty && day == to)
        let inside = !from.isEmpty && !to.isEmpty && day > from && day < to
        let off = blocked(day)
        Button { tap(day) } label: {
            Text(String(Int(day.suffix(2)) ?? 0))
                .font(Theme.text(15, weight: isEnd || inside ? .bold : .medium))
                .monospacedDigit()
                .foregroundStyle(isEnd ? Theme.onBlue : (off ? Theme.inkSoft.opacity(0.5) : Theme.inkStrong))
                .frame(maxWidth: .infinity, minHeight: 40)
                .background {
                    if isEnd {
                        Circle().fill(Theme.blue)
                    } else if inside {
                        Rectangle().fill(Theme.wash(Theme.aqua, 32))
                    } else if day == DayKeys.today {
                        Circle().strokeBorder(Theme.borderStrong, lineWidth: Theme.borderWidth)
                    }
                }
        }
        .buttonStyle(.plain)
        .disabled(off)
        .accessibilityLabel(DayKeys.full(day))
        .accessibilityAddTraits(isEnd ? .isSelected : [])
    }

    private func tap(_ day: String) {
        if single {
            finish(day, day)
        } else if choosingEnd, let gap = DayKeys.between(draftStart, day), gap >= minLength {
            finish(draftStart, day)
        } else {
            // First tap, or a day before the start: that's the start.
            draftStart = day
        }
    }

    private func finish(_ from: String, _ to: String) {
        onPick(from, to)
        dismiss()
    }
}

/// A month as a grid of days ("yyyy-MM"), weeks from the locale's first weekday, six rows so the
/// arrows stay under the finger.
private struct MonthGrid<Cell: View>: View {
    let month: String
    let onMonth: (String) -> Void
    let showsArrows: Bool
    @ViewBuilder let cell: (String) -> Cell

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = DayKeys.utc
        calendar.locale = .app
        return calendar
    }

    private var first: Date? { DayKeys.date(month + "-01") }

    private var title: String {
        guard let first else { return month }
        let f = DateFormatter()
        f.locale = .app
        f.timeZone = DayKeys.utc
        f.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        let text = f.string(from: first)
        return text.prefix(1).uppercased() + text.dropFirst()
    }

    private var days: [String?] {
        guard let first else { return [] }
        let weekday = calendar.component(.weekday, from: first)
        let lead = (weekday - calendar.firstWeekday + 7) % 7
        let count = calendar.range(of: .day, in: .month, for: first)?.count ?? 30
        var out: [String?] = Array(repeating: nil, count: lead)
        out += (0..<count).map { DayKeys.key(first.addingTimeInterval(Double($0) * 86_400)) }
        while out.count < 42 { out.append(nil) }
        return out
    }

    private var weekdays: [String] {
        let symbols = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        return (0..<7).map { symbols[(start + $0) % 7] }
    }

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title).font(.brandHeading(17, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Spacer()
                if showsArrows {
                    IconCircleButton(systemImage: "chevron-left", label: L("Previous month"), size: 32, bordered: false) { onMonth(RangePickerMonth.add(month, -1)) }
                    IconCircleButton(systemImage: "chevron-right", label: L("Next month"), size: 32, bordered: false) { onMonth(RangePickerMonth.add(month, 1)) }
                }
            }
            let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { _, name in
                    Text(name).font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkSoft).frame(maxWidth: .infinity)
                }
                ForEach(Array(days.enumerated()), id: \.offset) { _, day in
                    if let day { cell(day) } else { Color.clear.frame(height: 40) }
                }
            }
        }
        .frame(minWidth: 280, maxWidth: 340)
    }
}

private enum RangePickerMonth {
    static func add(_ month: String, _ months: Int) -> String {
        let parts = month.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2 else { return month }
        let total = parts[0] * 12 + (parts[1] - 1) + months
        return String(format: "%04d-%02d", total / 12, total % 12 + 1)
    }
}

// MARK: - Times

/// The parts of a day, by the minute each ends (web `timesByPart`).
enum TimeParts {
    static let parts: [(name: String, until: Int)] = [("Before dawn", 6 * 60), ("Morning", 12 * 60), ("Afternoon", 19 * 60), ("Evening", 24 * 60)]

    /// The times ("HH:mm") under the part of the day they are in; a part with none is left out.
    static func timesByPart(_ options: [String]) -> [(name: String, times: [String])] {
        parts.enumerated().compactMap { index, part in
            let from = index == 0 ? 0 : parts[index - 1].until
            let times = options.filter { option in
                let minute = TimeField.minutes(option) ?? 0
                return minute >= from && minute < part.until
            }
            return times.isEmpty ? nil : (part.name, times)
        }
    }

    /// The part's words in the app's language.
    static func title(_ name: String) -> String {
        switch name {
        case "Before dawn": L("Before dawn")
        case "Morning": L("Morning")
        case "Afternoon": L("Afternoon")
        default: L("Evening")
        }
    }
}

/// The times pop-up (web `TimeSelect`'s list): the parts of the day as sticky butter bands, the
/// times four to a row (two for half hours) on the muted ground, the chosen one filled PAW Blue.
/// An empty choice ("No set time") goes first, across the row.
/// `inline: true` is the same grid inside a form (`TimeGridField`, a request's free times): no
/// scroll of its own, the parts' bands rounded, and a pick closes nothing.
struct TimePicker: View {
    let value: String
    let options: [String]
    var emptyTitle: String? = nil
    var columns: Int = 4
    /// The words for a time; nil is `TimeField.clock` ("14:30" → "2:30 p. m.").
    var label: ((String) -> String)? = nil
    var inline: Bool = false
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if inline { grid } else { popUp }
    }

    /// In a form: each part's band, then its times.
    private var grid: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let emptyTitle { cell("", title: emptyTitle) }
            ForEach(TimeParts.timesByPart(options), id: \.name) { part in
                VStack(alignment: .leading, spacing: 8) {
                    Text(TimeParts.title(part.name))
                        .font(.brandHeading(14, relativeTo: .subheadline))
                        .foregroundStyle(Theme.inkStrong)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                        ForEach(part.times, id: \.self) { time in cell(time, title: label?(time) ?? TimeField.clock(time)) }
                    }
                }
            }
        }
    }

    private var popUp: some View {
        VStack(spacing: 0) {
            PickerHead(text: L("Choose a time"))
            times
        }
        .frame(minWidth: 300, idealWidth: 352, maxHeight: 520)
        .background(Theme.surface)
    }

    private var times: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    if let emptyTitle {
                        cell("", title: emptyTitle).padding(.horizontal, 20).padding(.bottom, 8)
                    }
                    ForEach(TimeParts.timesByPart(options), id: \.name) { part in
                        Section {
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                                ForEach(part.times, id: \.self) { time in cell(time, title: label?(time) ?? TimeField.clock(time)).id(time) }
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 16)
                        } header: {
                            Text(TimeParts.title(part.name))
                                .font(Theme.text(13, weight: .bold)).foregroundStyle(Theme.inkSoft)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 20).padding(.vertical, 8)
                                .background(Theme.surface)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                }
            }
            .onAppear { if !value.isEmpty { proxy.scrollTo(value, anchor: .center) } }
        }
    }

    private func cell(_ time: String, title: String) -> some View {
        let chosen = time == value
        return Button {
            onPick(time)
            if !inline { dismiss() }
        } label: {
            Text(title)
                .font(Theme.text(13, weight: .semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .foregroundStyle(chosen ? Theme.onBlue : Theme.inkStrong)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(chosen ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.surfaceMuted),
                            in: RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// The times of a day as a grid inside the form (web `TimeSelect`'s list, shown in place instead of
/// a pop-up): a `FormField` tile with its mark and name, the parts of the day, the chosen time
/// filled PAW Blue. `value` and `options` are "HH:mm".
struct TimeGridField: View {
    let label: String
    let value: String
    let options: [String]
    var key: String? = nil
    var form: FormState? = nil
    var icon: String? = "clock-3"
    var hue: Hue? = nil
    var hint: String? = nil
    var required: Bool = false
    var emptyTitle: String? = nil
    var columns: Int = 4
    /// The words for a time; nil is `TimeField.clock`.
    var timeLabel: ((String) -> String)? = nil
    let onPick: (String) -> Void

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, required: required, icon: icon, hue: hue, below: true) {
            TimePicker(value: value, options: options, emptyTitle: emptyTitle, columns: columns, label: timeLabel, inline: true) { time in
                if let key { form?.clear(key) }
                onPick(time)
            }
        }
    }
}
