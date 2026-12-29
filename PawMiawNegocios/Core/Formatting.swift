//
//  Formatting.swift
//  PawMiawNegocios
//
//  Money, dates and names, formatted the way the web's business side shows
//  them. Amounts travel in cents; dates as ISO-8601 strings; a business's
//  day is read on its own clock (`Workspace.shared.timeZone`).
//

import Foundation

enum PetWeight {
    static func grams(_ text: String, unitInGrams: Double = 1_000, maximumGrams: Int? = nil) -> Int? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".")
        guard let value = Double(cleaned) else { return nil }
        let unrounded = value * unitInGrams
        // The API accepts integers that JavaScript can represent without losing precision.
        let maximum = maximumGrams ?? 9_007_199_254_740_991
        guard unrounded <= Double(maximum), let grams = Int(exactly: unrounded.rounded()), grams > 0 else { return nil }
        return grams
    }
}

enum Money {
    static func symbol(for currency: String? = nil) -> String {
        switch (currency ?? Workspace.shared.currency).uppercased() {
        case "EUR": "€"
        case "PEN": "S/"
        case "GTQ": "Q"
        case "CRC": "₡"
        default: "$"
        }
    }

    /// "$1,234.50 MXN" — the web's `formatMoney`.
    static func format(_ cents: Int?, currency: String? = nil) -> String {
        let value = Double(cents ?? 0) / 100
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: LocalizationManager.shared.currentLanguage == .spanish ? "es_MX" : "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        let number = formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value)
        let code = (currency ?? Workspace.shared.currency).uppercased()
        return "\(symbol(for: code))\(number) \(code)"
    }

    /// "$1,234.50" without the currency, for tight rows.
    static func short(_ cents: Int?, currency: String? = nil) -> String {
        let value = Double(cents ?? 0) / 100
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: LocalizationManager.shared.currentLanguage == .spanish ? "es_MX" : "en_US")
        formatter.numberStyle = .decimal
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return symbol(for: currency) + (formatter.string(from: NSNumber(value: value)) ?? String(format: "%.2f", value))
    }

    /// An amount typed by a person to cents; nil when there is none or it can't be read.
    static func parse(_ text: String) -> Int? {
        if case .amount(let cents) = read(text) { return cents }
        return nil
    }

    enum Reading: Equatable {
        case empty
        case unreadable
        case amount(Int)
    }

    /// The web's one reader of typed amounts (`src/lib/money-input.ts`), same rules: a point is the
    /// decimal mark, a comma before exactly three digits groups thousands ("1,500"), a lone comma
    /// before one or two is the decimal mark, with both the last one is ("1.500,00"), and spaces,
    /// apostrophes or several points group ("1.500.000"). What can't be read safely is refused,
    /// never guessed: "45.000" is forty-five, or forty-five thousand.
    static func read(_ text: String) -> Reading {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !body.isEmpty else { return .empty }
        func matches(_ value: String, _ pattern: String) -> Bool { value.range(of: pattern, options: .regularExpression) != nil }
        guard matches(body, "[0-9]"), !matches(body, "^[^0-9.,]*[-−–]") else { return .unreadable }
        let code = "(?:MXN|USD|COP|EUR|ARS|CLP|PEN|GTQ|CRC)"
        body = body.replacingOccurrences(of: "^(?:\(code)\\s*[$€£]?|(?:MX|US)?[$€£])\\s*", with: "", options: [.regularExpression, .caseInsensitive])
        body = body.replacingOccurrences(of: "\\s*(?:\(code)|[$€£])$", with: "", options: [.regularExpression, .caseInsensitive])
        body = body.replacingOccurrences(of: "(?<=[0-9])[ \u{00a0}\u{202f}'’](?=[0-9]{3}(?![0-9]))", with: "", options: .regularExpression)
        guard matches(body, "^[0-9.,]+$") else { return .unreadable }

        func grouped(_ value: String, _ mark: Character) -> Bool { matches(value, "^[0-9]{1,3}(\\\(mark)[0-9]{3})+$") }
        let points = body.filter { $0 == "." }.count
        let commas = body.filter { $0 == "," }.count
        var whole = body
        var decimals = ""
        if points > 0 && commas > 0 {
            let decimalMark: Character = body.lastIndex(of: ".")! > body.lastIndex(of: ",")! ? "." : ","
            let groupMark: Character = decimalMark == "." ? "," : "."
            let parts = body.split(separator: decimalMark, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, grouped(parts[0], groupMark) else { return .unreadable }
            whole = parts[0].filter { $0 != groupMark }
            decimals = parts[1]
        } else if points + commas > 1 {
            let mark: Character = commas > 0 ? "," : "."
            guard grouped(body, mark) else { return .unreadable }
            whole = body.filter { $0 != mark }
        } else if points + commas == 1 {
            let mark: Character = commas > 0 ? "," : "."
            let parts = body.split(separator: mark, omittingEmptySubsequences: false).map(String.init)
            if mark == ",", parts[1].count == 3, matches(parts[0], "^[1-9][0-9]{0,2}$") {
                whole = parts[0] + parts[1]
            } else {
                whole = parts[0]
                decimals = parts[1]
            }
        }
        guard !(whole.isEmpty && decimals.isEmpty), decimals.count <= 2 else { return .unreadable }
        // The API and its JavaScript clients must be able to represent these cents exactly.
        let cents = (whole.isEmpty ? "0" : whole) + decimals.padding(toLength: 2, withPad: "0", startingAt: 0)
        guard let value = Int(cents), value <= 9_999_999_999_999 else { return .unreadable }
        return .amount(value)
    }

    /// What a money box shows once the cursor leaves it: the amount as it was understood ("1,500"
    /// becomes "1,500.00"), so a misreading is seen before saving. Unreadable text stays as typed.
    static func tidy(_ text: String) -> String {
        guard let cents = parse(text) else { return text }
        return String(short(cents).dropFirst())
    }

    /// The sentence under an amount that can't be read.
    static var unreadableMessage: String { L("This amount isn’t clear. Write it like 45000 or 45,000.00.") }

    /// Cents as the text a money field starts with ("123.50").
    static func input(_ cents: Int?) -> String {
        guard let cents else { return "" }
        return String(format: "%.2f", Double(cents) / 100)
    }
}

enum DateText {
    private static let isoFractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f
    }()

    /// An ISO timestamp, a "yyyy-MM-dd" day (noon on the business's clock) or epoch seconds/ms.
    static func parse(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        if let date = isoFractional.date(from: value) ?? isoPlain.date(from: value) { return date }
        if value.count == 10, let day = dayFormatter(Workspace.shared.timeZone).date(from: value) {
            return day.addingTimeInterval(12 * 3600)
        }
        if let number = Double(value) { return Date(timeIntervalSince1970: number > 1e12 ? number / 1000 : number) }
        // "2026-11-04 10:00:00" (SQLite)
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f.date(from: value)
    }

    static func iso(_ date: Date) -> String { isoFractional.string(from: date) }

    static func dayFormatter(_ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = zone; f.dateFormat = "yyyy-MM-dd"; return f
    }

    /// "2026-11-04" on the business's clock.
    static func dayKey(_ date: Date = Date(), zone: TimeZone? = nil) -> String {
        dayFormatter(zone ?? Workspace.shared.timeZone).string(from: date)
    }

    private static func format(_ date: Date, _ template: String, zone: TimeZone) -> String {
        let f = DateFormatter()
        f.locale = .app
        f.timeZone = zone
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: date)
    }

    /// "10:30 a.m."
    static func time(_ date: Date?, zone: TimeZone? = nil) -> String {
        guard let date else { return "—" }
        return format(date, "jmm", zone: zone ?? Workspace.shared.timeZone)
    }
    static func time(_ iso: String?) -> String { time(parse(iso)) }

    /// "mié 4 nov"
    static func day(_ date: Date?, zone: TimeZone? = nil) -> String {
        guard let date else { return "—" }
        return format(date, "EEEdMMM", zone: zone ?? Workspace.shared.timeZone)
    }
    static func day(_ iso: String?) -> String { day(parse(iso)) }

    /// "miércoles 4 de noviembre"
    static func longDay(_ date: Date?, zone: TimeZone? = nil) -> String {
        guard let date else { return "—" }
        return format(date, "EEEEdMMMM", zone: zone ?? Workspace.shared.timeZone)
    }

    /// "4 nov 2026"
    static func date(_ date: Date?, zone: TimeZone? = nil) -> String {
        guard let date else { return "—" }
        return format(date, "dMMMyyyy", zone: zone ?? Workspace.shared.timeZone)
    }
    static func date(_ iso: String?) -> String { date(parse(iso)) }

    /// "mié 4 nov, 10:30 a.m." — or "Hoy, 10:30 a.m." / "Mañana, …".
    static func dayTime(_ date: Date?, zone: TimeZone? = nil) -> String {
        guard let date else { return "—" }
        return "\(relativeDay(date, zone: zone)), \(time(date, zone: zone))"
    }
    static func dayTime(_ iso: String?) -> String { dayTime(parse(iso)) }

    /// "Hoy", "Mañana", "Ayer" or the short day.
    static func relativeDay(_ date: Date, zone: TimeZone? = nil) -> String {
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = zone ?? Workspace.shared.timeZone
        if calendar.isDateInToday(date) { return L("Today") }
        if calendar.isDateInTomorrow(date) { return L("Tomorrow") }
        if calendar.isDateInYesterday(date) { return L("Yesterday") }
        return day(date, zone: zone)
    }

    /// The same inside a sentence: "tomorrow", "Dec 12" ("Next visit tomorrow").
    static func dayInText(_ date: Date) -> String {
        let calendar = calendar
        if calendar.isDateInToday(date) || calendar.isDateInTomorrow(date) || calendar.isDateInYesterday(date) { return relativeDay(date).lowercased(with: .app) }
        return format(date, calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? "dMMM" : "dMMMyyyy", zone: calendar.timeZone)
    }

    /// "hace 5 min" / "in 2 h".
    static func ago(_ date: Date?) -> String {
        guard let date else { return "—" }
        let f = RelativeDateTimeFormatter(); f.locale = .app; f.unitsStyle = .short
        return f.localizedString(for: date, relativeTo: Date())
    }
    static func ago(_ iso: String?) -> String { ago(parse(iso)) }

    /// The business's calendar (its clock, Monday first).
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = Workspace.shared.timeZone
        calendar.firstWeekday = 2
        calendar.locale = .app
        return calendar
    }
}

enum NameText {
    /// "MG" from "María García".
    /// "Dra. Vera Campos" → "Vera Campos": a title is not part of anyone's initials.
    private static func withoutTitle(_ name: String?) -> String {
        let words = (name ?? "").split(whereSeparator: \.isWhitespace)
        let titles: Set<String> = ["dr", "dra", "mvz", "lic", "ing", "mr", "mrs", "ms", "prof", "profa"]
        guard words.count > 1, titles.contains(words[0].lowercased().filter { $0.isLetter }) else { return words.joined(separator: " ") }
        return words.dropFirst().joined(separator: " ")
    }

    static func initials(_ name: String?) -> String {
        let words = withoutTitle(name).split(separator: " ").prefix(2)
        let letters = words.compactMap { $0.first }.map { String($0) }.joined()
        return letters.isEmpty ? "?" : letters.uppercased()
    }

    /// The first two letters of a name ("Prueba Destino" → "PR"), as the web's client avatars draw them.
    static func firstLetters(_ name: String?) -> String {
        let letters = withoutTitle(name).filter { $0.isLetter }.prefix(2)
        return letters.isEmpty ? "?" : String(letters).uppercased()
    }

    static func firstName(_ name: String?) -> String {
        (name ?? "").split(separator: " ").first.map(String.init) ?? ""
    }
}

extension String {
    /// nil for an empty or blank string.
    nonisolated var nonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

extension Optional where Wrapped == String {
    nonisolated var nonEmpty: String? { self?.nonEmpty }
}
