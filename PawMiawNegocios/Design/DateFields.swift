//
//  DateFields.swift
//  PawMiawNegocios
//
//  The app's date and time fields, on the business's clock, each a `FormField`
//  tile that opens the shared pop-ups (DayPicker.swift):
//  - `DayField`: a calendar day as "yyyy-MM-dd" (a stay's nights, a lot's expiry),
//    optionally empty and clearable.
//  - `DateTimeField`: a moment (a dose given, an admission): its day from the
//    day pop-up, its time beside it.
//  - `OptionalDateField`: a moment that may stay empty until chosen.
//  - `TimeField`: an "HH:mm" picked from the day's quarter hours, by part of the day.
//

import SwiftUI

struct DayField: View {
    let label: String
    @Binding var day: String
    var min: String? = nil
    var max: String? = nil
    var key: String? = nil
    var form: FormState? = nil
    var hint: String? = nil
    var optional: Bool = false
    /// Empty is allowed: shows "Choose the date", and the pop-up offers Clear.
    var clearable: Bool = false
    var emptyTitle: String = L("Choose the date")
    /// With `clearable`, whether the pop-up's Clear empties it again (off for a required day that starts empty).
    var showsClear: Bool = true

    /// The red * (web RequiredMark).
    var required: Bool = false
    /// A day that has already happened (a birthday): nothing after today, no shortcuts.
    var pastOnly: Bool = false
    /// The tile's mark (a Lucide name).
    var icon: String? = nil

    @State private var open = false

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional, required: required, icon: icon, picks: true) {
            Button { open = true } label: {
                Text(day.isEmpty ? emptyTitle : DayKeys.short(day))
                    .foregroundStyle(day.isEmpty ? Theme.inkSoft : Theme.inkStrong)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .fieldChrome(invalid: key.flatMap { form?.error($0) } != nil)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(day.isEmpty ? emptyTitle : DayKeys.full(day))
            .opensOnTileTap { open = true }
            .pickerPopover(isPresented: $open, height: 560) {
                DayPicker(day: day, min: min, max: max, pastOnly: pastOnly, clearable: clearable && showsClear) { picked in
                    day = picked
                    if let key { form?.clear(key) }
                }
            }
        }
    }
}

/// A moment's day (the day pop-up) and, with `.hourAndMinute`, its time beside it.
private struct MomentControl: View {
    let label: String
    let date: Date?
    let zone: TimeZone
    let min: Date?
    let max: Date?
    let components: DatePickerComponents
    let placeholder: String
    let invalid: Bool
    let onChange: (Date) -> Void

    @State private var open = false

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    private var hasDay: Bool { components.contains(.date) }
    private var hasTime: Bool { components.contains(.hourAndMinute) }

    var body: some View {
        HStack(spacing: 8) {
            if hasDay {
                Button { open = true } label: {
                    Text(date.map { DateText.date($0, zone: zone) } ?? placeholder)
                        .foregroundStyle(date == nil ? Theme.inkSoft : Theme.inkStrong)
                        .lineLimit(1)
                        .frame(maxWidth: hasTime ? nil : .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
                .opensOnTileTap { open = true }
                .pickerPopover(isPresented: $open, height: 560) {
                    DayPicker(day: date.map { DateText.dayKey($0, zone: zone) } ?? "",
                              min: min.map { DateText.dayKey($0, zone: zone) },
                              max: max.map { DateText.dayKey($0, zone: zone) }) { picked in
                        pick(day: picked)
                    }
                }
            }
            if hasTime, let date {
                if hasDay { Text("·").foregroundStyle(Theme.inkSoft) }
                DatePicker("", selection: Binding(get: { date }, set: onChange), in: (min ?? .distantPast)...(max ?? .distantFuture), displayedComponents: .hourAndMinute)
                    .labelsHidden()
                    .tint(Theme.blue)
                    .environment(\.timeZone, zone)
                    .environment(\.locale, .app)
                    .accessibilityLabel(LF("%@, time", label))
            }
            Spacer(minLength: 0)
        }
        .fieldChrome(invalid: invalid)
    }

    /// The day chosen, keeping the time of day; within min and max.
    private func pick(day: String) {
        guard let noon = DayKeys.date(day) else { return }
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = DayKeys.utc
        var parts = utc.dateComponents([.year, .month, .day], from: noon)
        let time = date.map { calendar.dateComponents([.hour, .minute], from: $0) }
        parts.hour = time?.hour ?? (hasTime ? 9 : 12)
        parts.minute = time?.minute ?? 0
        guard var picked = calendar.date(from: parts) else { return }
        if let min { picked = Swift.max(picked, min) }
        if let max { picked = Swift.min(picked, max) }
        onChange(picked)
    }
}

struct DateTimeField: View {
    let label: String
    @Binding var date: Date
    var zone: TimeZone? = nil
    var min: Date? = nil
    var max: Date? = nil
    var components: DatePickerComponents = [.date, .hourAndMinute]
    var key: String? = nil
    var form: FormState? = nil
    var hint: String? = nil

    /// The red * (web RequiredMark).
    var required: Bool = false
    /// The tile's mark (a Lucide name).
    var icon: String? = nil

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, required: required, icon: icon, picks: components == [.date]) {
            MomentControl(label: label, date: date, zone: zone ?? Workspace.shared.timeZone, min: min, max: max, components: components,
                          placeholder: L("Choose the date"), invalid: key.flatMap { form?.error($0) } != nil) { value in
                date = value
                if let key { form?.clear(key) }
            }
        }
    }
}

struct OptionalDateField: View {
    let label: String
    @Binding var date: Date?
    var placeholder: String = L("Choose the date")
    var zone: TimeZone? = nil
    var min: Date? = nil
    var max: Date? = nil
    var components: DatePickerComponents = [.date]
    /// Where the picker starts when chosen (clamped to min/max).
    var defaultDate: Date = Date()
    var key: String? = nil
    var form: FormState? = nil
    var hint: String? = nil
    var optional: Bool = true

    /// The red * (web RequiredMark).
    var required: Bool = false
    /// The tile's mark (a Lucide name).
    var icon: String? = nil

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional, required: required, icon: icon, picks: date == nil || components == [.date]) {
            HStack(spacing: 8) {
                if components == [.hourAndMinute] && date == nil {
                    // A time alone starts from its default when tapped.
                    Button { set(defaultDate) } label: {
                        Text(placeholder).foregroundStyle(Theme.inkSoft).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .fieldChrome(invalid: key.flatMap { form?.error($0) } != nil)
                } else {
                    MomentControl(label: label, date: date, zone: zone ?? Workspace.shared.timeZone, min: min, max: max, components: components,
                                  placeholder: placeholder, invalid: key.flatMap { form?.error($0) } != nil) { set($0) }
                }
                if date != nil {
                    Button { date = nil } label: { Glyph("circle-x", size: 18).foregroundStyle(Theme.inkSoft) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Clear the date"))
                }
            }
        }
    }

    private func set(_ value: Date) {
        var start = value
        if let min { start = Swift.max(start, min) }
        if let max { start = Swift.min(start, max) }
        date = start
        if let key { form?.clear(key) }
    }
}

/// An "HH:mm" from the day's quarter hours (`from`…`to`), shown on the app's clock style; the tile
/// opens the times by part of the day (`TimePicker`).
struct TimeField: View {
    let label: String
    @Binding var value: String
    var from: String = "06:00"
    var to: String = "22:00"
    var stepMinutes: Int = 15
    var allowsEmpty: Bool = false
    var emptyTitle: String = L("No set time")
    var key: String? = nil
    var form: FormState? = nil
    var optional: Bool = false

    /// The red * (web RequiredMark).
    var required: Bool = false
    /// The tile's mark (a Lucide name).
    var icon: String? = nil
    var hint: String? = nil

    @State private var open = false

    var body: some View {
        var options = Self.times(from: from, to: to, step: stepMinutes)
        if !value.isEmpty, !options.contains(value) { options.append(value); options.sort() }
        return FormField(label: label, key: key, hint: hint, form: form, optional: optional, required: required, icon: icon, picks: true) {
            Button { open = true } label: {
                Text(value.isEmpty ? (allowsEmpty ? emptyTitle : L("Choose")) : Self.clock(value))
                    .foregroundStyle(value.isEmpty ? Theme.inkSoft : Theme.inkStrong)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .fieldChrome(invalid: key.flatMap { form?.error($0) } != nil)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityValue(value.isEmpty ? emptyTitle : Self.clock(value))
            .opensOnTileTap { open = true }
            .pickerPopover(isPresented: $open, height: 480) {
                TimePicker(value: value, options: options, emptyTitle: allowsEmpty ? emptyTitle : nil, columns: stepMinutes == 30 ? 2 : 4) { picked in
                    value = picked
                    if let key { form?.clear(key) }
                }
            }
        }
    }

    static func minutes(_ hhmm: String) -> Int? {
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    nonisolated static func hhmm(_ minutes: Int) -> String { String(format: "%02d:%02d", minutes / 60, minutes % 60) }

    static func times(from: String, to: String, step: Int = 15) -> [String] {
        guard let start = minutes(from), let end = minutes(to), step > 0, start <= end else { return [] }
        return stride(from: start, through: end, by: step).map(hhmm)
    }

    /// "14:30" → "2:30 p. m." in the app's language.
    static func clock(_ hhmm: String) -> String {
        guard let total = minutes(hhmm) else { return hhmm }
        var parts = DateComponents()
        parts.hour = total / 60
        parts.minute = total % 60
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        guard let date = calendar.date(from: parts) else { return hhmm }
        return DateText.time(date, zone: TimeZone(identifier: "UTC")!)
    }
}
