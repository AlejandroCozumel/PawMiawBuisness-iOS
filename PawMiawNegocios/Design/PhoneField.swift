//
//  PhoneField.swift
//  PawMiawNegocios
//
//  A phone number with its country (web components/ui/phone-input.tsx): the
//  name above the box, as every field without a mark (`FormField`); in the
//  box the country is the tinted left part (its flag and "+52", a tap opens a
//  searchable list of dialing codes) and the number beside it, on the phone pad.
//
//  The value is E.164 ("+525512345678") or "" — the one shape the server
//  stores and every screen can format. An older free-text number is read in
//  and shown as its number, and written in that shape once it is edited; a
//  whole number pasted or autofilled ("+54 9 11 1234-5678") is adopted with
//  its own country.
//

import SwiftUI

/// Dialing codes and the reading of stored numbers.
enum PhoneText {
    /// ISO country → its calling code (ITU E.164), without the "+".
    static let callingCodes: [String: String] = {
        let table = """
        AD376 AE971 AF93 AG1 AI1 AL355 AM374 AO244 AR54 AS1 AT43 AU61 AW297 AX358 AZ994 BA387 BB1 BD880 BE32 BF226 BG359 BH973 \
        BI257 BJ229 BL590 BM1 BN673 BO591 BQ599 BR55 BS1 BT975 BW267 BY375 BZ501 CA1 CC61 CD243 CF236 CG242 CH41 CI225 CK682 \
        CL56 CM237 CN86 CO57 CR506 CU53 CV238 CW599 CX61 CY357 CZ420 DE49 DJ253 DK45 DM1 DO1 DZ213 EC593 EE372 EG20 EH212 ER291 \
        ES34 ET251 FI358 FJ679 FK500 FM691 FO298 FR33 GA241 GB44 GD1 GE995 GF594 GG44 GH233 GI350 GL299 GM220 GN224 GP590 GQ240 \
        GR30 GT502 GU1 GW245 GY592 HK852 HN504 HR385 HT509 HU36 ID62 IE353 IL972 IM44 IN91 IO246 IQ964 IR98 IS354 IT39 JE44 \
        JM1 JO962 JP81 KE254 KG996 KH855 KI686 KM269 KN1 KP850 KR82 KW965 KY1 KZ7 LA856 LB961 LC1 LI423 LK94 LR231 LS266 LT370 \
        LU352 LV371 LY218 MA212 MC377 MD373 ME382 MF590 MG261 MH692 MK389 ML223 MM95 MN976 MO853 MP1 MQ596 MR222 MS1 MT356 \
        MU230 MV960 MW265 MX52 MY60 MZ258 NA264 NC687 NE227 NF672 NG234 NI505 NL31 NO47 NP977 NR674 NU683 NZ64 OM968 PA507 \
        PE51 PF689 PG675 PH63 PK92 PL48 PM508 PR1 PS970 PT351 PW680 PY595 QA974 RE262 RO40 RS381 RU7 RW250 SA966 SB677 SC248 \
        SD249 SE46 SG65 SH290 SI386 SJ47 SK421 SL232 SM378 SN221 SO252 SR597 SS211 ST239 SV503 SX1 SY963 SZ268 TC1 TD235 TG228 \
        TH66 TJ992 TK690 TL670 TM993 TN216 TO676 TR90 TT1 TV688 TW886 TZ255 UA380 UG256 US1 UY598 UZ998 VA39 VC1 VE58 VG1 VI1 \
        VN84 VU678 WF681 WS685 XK383 YE967 YT262 ZA27 ZM260 ZW263
        """
        var codes: [String: String] = [:]
        for entry in table.split(separator: " ") where entry.count > 2 {
            codes[String(entry.prefix(2))] = String(entry.dropFirst(2))
        }
        return codes
    }()

    /// Where a code is shared, the country a bare "+1"/"+7"/"+44" opens on.
    private static let primary: [String: String] = ["1": "US", "7": "RU", "44": "GB", "47": "NO", "61": "AU", "212": "MA", "262": "RE", "290": "SH",
                                                    "358": "FI", "39": "IT", "590": "GP", "599": "CW"]

    /// The country to start on: the business's, else the app's language (Spanish → Mexico, English → US).
    static var defaultCountry: String {
        if let country = Workspace.shared.current?.country?.uppercased(), callingCodes[country] != nil { return country }
        return LocalizationManager.shared.currentLanguage == .english ? "US" : "MX"
    }

    static func code(_ country: String) -> String { callingCodes[country.uppercased()] ?? "" }

    /// 🇲🇽 from "MX".
    static func flag(_ country: String) -> String {
        country.uppercased().unicodeScalars.compactMap { Unicode.Scalar(127_397 + $0.value) }.map(String.init).joined()
    }

    /// The country and national digits of an E.164 number ("+525512345678" → MX, "5512345678"),
    /// reading its longest known code; `preferring` wins where a code is shared.
    static func split(_ e164: String, preferring: String? = nil) -> (country: String, national: String)? {
        guard e164.hasPrefix("+") else { return nil }
        let digits = e164.filter(\.isNumber)
        for length in stride(from: min(3, digits.count), through: 1, by: -1) {
            let code = String(digits.prefix(length))
            let countries = callingCodes.filter { $0.value == code }.map(\.key)
            guard !countries.isEmpty else { continue }
            let country = preferring.flatMap { countries.contains($0) ? $0 : nil } ?? primary[code] ?? countries.sorted()[0]
            return (country, String(digits.dropFirst(length)))
        }
        return nil
    }

    /// Whatever is stored ("+52 55 1234 5678", "55 1234 5678", "0052…", "52 55…") as E.164 under
    /// `country`; nil when there are no digits to read.
    static func e164(_ value: String?, country: String) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let digits = raw.filter(\.isNumber)
        guard digits.count >= 4 else { return nil }
        if raw.hasPrefix("+") { return "+" + digits }
        if digits.hasPrefix("00") { return "+" + digits.dropFirst(2) }
        let code = code(country)
        // "52 55 1234 5678" under Mexico: the code was already there, without its "+".
        if !code.isEmpty, digits.hasPrefix(code), digits.count > 10 { return "+" + digits }
        return "+" + code + digits
    }

    /// A number to read: "+52 55 1234 5678", "+1 (555) 123-4567"; text that isn't one stays as it is.
    static func display(_ value: String) -> String {
        guard let e164 = e164(value, country: defaultCountry), let parts = split(e164) else { return value }
        return "+\(code(parts.country)) \(grouped(parts.national, country: parts.country))"
    }

    /// The national digits in readable groups.
    static func grouped(_ digits: String, country: String) -> String {
        let chars = Array(digits)
        func groups(_ sizes: [Int]) -> String {
            var out: [String] = []
            var at = 0
            for size in sizes where at < chars.count {
                out.append(String(chars[at..<min(chars.count, at + size)]))
                at += size
            }
            if at < chars.count { out.append(String(chars[at...])) }
            return out.joined(separator: " ")
        }
        switch (code(country), chars.count) {
        case ("1", 10): return "(\(String(chars[0..<3]))) \(String(chars[3..<6]))-\(String(chars[6...]))"
        case (_, 10): return groups([2, 4, 4])
        case (_, 9): return groups([3, 3, 3])
        case (_, 8): return groups([4, 4])
        default: return groups([3, 3, 4])
        }
    }

    /// True for "" (no phone) or a number with a country and enough digits to dial (7–15).
    static func isValidOptional(_ value: String?) -> Bool {
        guard let value = value?.nonEmpty else { return true }
        guard value.hasPrefix("+"), let parts = split(value) else { return false }
        return (7...15).contains(parts.national.count + code(parts.country).count) && parts.national.count >= 4
    }
}

/// A phone number with its country (web `PhoneInput` in a `FormField`): the name above, the flag
/// and "+52" on the box's tinted left part and the number beside it. `phone` is E.164 or "".
struct PhoneField: View {
    let label: String
    @Binding var phone: String
    var key: String? = nil
    var form: FormState? = nil
    var hint: String? = nil
    var optional: Bool = false
    var required: Bool = false
    var prompt: String? = nil
    /// The country to start on when there is no number yet (the business's otherwise).
    var defaultCountry: String? = nil

    @State private var country = ""
    @State private var national = ""
    @State private var choosing = false
    /// What this field last sent up: anything else arriving came from outside (a saved client loading).
    @State private var emitted: String?
    @FocusState private var typing: Bool
    @Environment(\.formHue) private var blockHue

    init(_ label: String, phone: Binding<String>, key: String? = nil, form: FormState? = nil, hint: String? = nil, optional: Bool = false,
         required: Bool = false, prompt: String? = nil, defaultCountry: String? = nil) {
        self.label = label
        self._phone = phone
        self.key = key
        self.form = form
        self.hint = hint
        self.optional = optional
        self.required = required
        self.prompt = prompt
        self.defaultCountry = defaultCountry
    }

    private var error: String? { key.flatMap { form?.error($0) } }
    private var hue: Hue { blockHue ?? .sky }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }
    private var startCountry: String { defaultCountry?.uppercased() ?? PhoneText.defaultCountry }
    /// Saved text that isn't a number: it says so under the tile.
    private var unreadable: Bool { !phone.isEmpty && PhoneText.e164(phone, country: startCountry) == nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label, required: required, optional: optional).padding(.bottom, 2)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    countryButton
                    VStack(alignment: .leading, spacing: 0) {
                        TextField(prompt ?? "", text: numberText)
                            .keyboardType(.phonePad)
                            .textContentType(.telephoneNumber)
                            .autocorrectionDisabled()
                            .focused($typing)
                            .font(Theme.text(15, weight: .bold))
                            .foregroundStyle(Theme.inkStrong)
                            .accessibilityLabel(label)
                    }
                    .padding(.horizontal, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { typing = true }
                }
                .frame(minHeight: 52)
                if unreadable {
                    VStack(alignment: .leading, spacing: 0) {
                        StitchedDivider()
                        HStack(spacing: 4) {
                            Text(LF("Saved as “%@”: type it again with its country, or", phone))
                            Button(L("remove it")) { set("") }.font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.blueText)
                        }
                        .font(Theme.text(12))
                        .foregroundStyle(Theme.inkSoft)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                    }
                }
            }
            .background(Theme.inputFill, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(error != nil ? Theme.coral : (typing ? Theme.mango : Theme.borderSoft), lineWidth: Theme.borderWidth))
            .overlay {
                if typing || error != nil {
                    shape.inset(by: -3).strokeBorder(error != nil ? Theme.coral.opacity(0.2) : Theme.mango.opacity(0.5), lineWidth: Theme.borderWidth)
                }
            }
            .animation(.easeOut(duration: 0.16), value: typing)
            if let error {
                Text(error).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.coralText).fixedSize(horizontal: false, vertical: true)
            }
            if let hint = hint?.nonEmpty {
                Text(hint).font(Theme.text(12)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
        }
        .id(key ?? label)
        .onAppear(perform: read)
        .onChange(of: phone) { _, value in if value != emitted { read() } }
        .sheet(isPresented: $choosing) {
            PhoneCountryPicker(selection: country) { picked in
                country = picked
                emit()
            }
        }
    }

    private var countryButton: some View {
        Button { choosing = true } label: {
            HStack(spacing: 6) {
                Text(PhoneText.flag(country.isEmpty ? startCountry : country)).font(.system(size: 20))
                Text("+\(PhoneText.code(country.isEmpty ? startCountry : country))").font(Theme.text(14, weight: .semibold)).monospacedDigit()
                Glyph("chevron-down", size: 13).opacity(0.6)
            }
            .foregroundStyle(Theme.inkStrong)
            .frame(width: 116)
            .frame(maxHeight: .infinity)
            // A rectangle, square where it meets the number: a bare style would be drawn in the tile's rounded shape.
            .background { Rectangle().fill(Theme.wash(hue.color, 22)) }
            .overlay(alignment: .trailing) { Rectangle().fill(Theme.borderSoft).frame(width: Theme.borderWidth) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L("Phone country"))
        .accessibilityValue("\(CountryPicker.name(country) ?? country) +\(PhoneText.code(country))")
    }

    /// The number as typed (digits), in readable groups once the field is left.
    private var numberText: Binding<String> {
        Binding(
            get: { typing ? national : PhoneText.grouped(national, country: country) },
            set: { typed in
                // A whole number (autofill, paste): taken with its own country.
                let trimmed = typed.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("+") || trimmed.filter(\.isNumber).hasPrefix("00"),
                   let whole = PhoneText.e164(trimmed, country: country), let parts = PhoneText.split(whole, preferring: country) {
                    country = parts.country
                    national = parts.national
                } else {
                    national = String(typed.filter(\.isNumber).prefix(15 - PhoneText.code(country).count))
                }
                emit()
            }
        )
    }

    /// The value from outside: its own country when it has one, else the field's.
    private func read() {
        let start = country.isEmpty ? startCountry : country
        if let e164 = PhoneText.e164(phone, country: start), let parts = PhoneText.split(e164, preferring: start) {
            country = parts.country
            national = parts.national
            // Older text ("+52 55 1234 5678") shows as its number and is sent as E.164 once edited;
            // left alone it stays as saved, so an untouched form isn't a change.
        } else {
            if country.isEmpty { country = start }
            if phone.isEmpty { national = "" }
        }
    }

    private func emit() {
        set(national.isEmpty ? "" : "+\(PhoneText.code(country))\(national)")
    }

    private func set(_ value: String) {
        emitted = value
        if value != phone { phone = value }
        if let key { form?.clear(key) }
    }
}

/// The dialing codes, searchable by country, "+52" or "MX" (accents and case ignored).
struct PhoneCountryPicker: View {
    let selection: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private static let known: Set<String> = ["MX", "US", "CO", "AR", "CL", "PE", "ES", "GT", "CR", "CA"]

    var body: some View {
        let needle = query.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .app)
        let digits = needle.filter(\.isNumber)
        let all = CountryPicker.all.filter { PhoneText.callingCodes[$0.code] != nil }
        let shown = all.filter { country in
            needle.isEmpty
                || country.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .app).contains(needle)
                || country.code.lowercased() == needle
                || (!digits.isEmpty && PhoneText.code(country.code).hasPrefix(digits))
        }
        let first = needle.isEmpty ? shown.filter { Self.known.contains($0.code) } : []
        let rest = needle.isEmpty ? shown.filter { !Self.known.contains($0.code) } : shown
        ProviderModal(title: L("Phone country"), systemImage: "phone", accent: .aqua) {
            VStack(alignment: .leading, spacing: 14) {
                SearchField(prompt: L("Search country or code"), text: $query, height: 44, shape: .field)
                if shown.isEmpty {
                    EmptyState(systemImage: "phone", title: L("No country found."), accent: Theme.aqua)
                } else {
                    if !first.isEmpty {
                        ListCard(style: .box) { rows(first) }
                    }
                    if !rest.isEmpty {
                        ListCard(style: .box) { rows(rest) }
                    }
                }
            }
        }
    }

    private func rows(_ countries: [(code: String, name: String)]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(countries.enumerated()), id: \.element.code) { index, country in
                if index > 0 { RowDivider() }
                let picked = country.code == selection
                Button { onPick(country.code); dismiss() } label: {
                    HStack(spacing: 12) {
                        Text(PhoneText.flag(country.code)).font(.system(size: 20))
                        Text(country.name)
                            .font(Theme.text(15, weight: picked ? .bold : .medium))
                            .foregroundStyle(Theme.inkStrong)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text("+\(PhoneText.code(country.code))")
                            .font(Theme.text(14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkSoft)
                        if picked { Glyph("check", size: 16).foregroundStyle(Theme.blue) }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(picked ? AnyShapeStyle(Theme.wash(Theme.blue, 8)) : AnyShapeStyle(Color.clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(picked ? .isSelected : [])
            }
        }
    }
}
