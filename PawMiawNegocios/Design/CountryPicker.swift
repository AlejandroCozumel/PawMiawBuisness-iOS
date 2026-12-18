//
//  CountryPicker.swift
//  PawMiawNegocios
//
//  Choosing a country: a field that shows the chosen one in the app's
//  language and opens a searchable list of every ISO country (accents and
//  case ignored, the two-letter code works too). Used by Home's "Confirma tu
//  región y dinero" and Team's Settings › Region and money.
//

import SwiftUI

struct CountryPicker: View {
    let selection: String
    let onPick: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    /// A two-letter code in the app's language ("MX" → "México").
    static func name(_ code: String?) -> String? {
        guard let code = code?.uppercased(), !code.isEmpty else { return nil }
        return Locale.app.localizedString(forRegionCode: code) ?? code
    }

    /// The countries PawMiaw knows the currency, tax and language of (backend `country-defaults.ts`).
    private static let known: Set<String> = ["MX", "US", "CO", "AR", "CL", "PE", "ES", "GT", "CR", "CA"]

    /// Every country, by name in the app's language.
    static var all: [(code: String, name: String)] {
        Locale.Region.isoRegions
            .filter { $0.identifier.count == 2 && $0.identifier.allSatisfy(\.isLetter) }
            .map { ($0.identifier, name($0.identifier) ?? $0.identifier) }
            .sorted { $0.name.localizedCompare($1.name) == .orderedAscending }
    }

    var body: some View {
        let needle = query.trimmingCharacters(in: .whitespaces).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .app)
        let shown = Self.all.filter { needle.isEmpty || $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .app).contains(needle) || $0.code.lowercased() == needle }
        let first = needle.isEmpty ? shown.filter { Self.known.contains($0.code) } : []
        let rest = needle.isEmpty ? shown.filter { !Self.known.contains($0.code) } : shown
        ProviderModal(title: L("Country"), systemImage: "globe", accent: .aqua) {
            VStack(alignment: .leading, spacing: 14) {
                SearchField(prompt: L("Search"), text: $query, height: 44, shape: .field)
                if shown.isEmpty {
                    EmptyState(systemImage: "globe", title: L("No country found."), accent: Theme.aqua)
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

/// The country as a form field: its name (or "Choose"), opening `CountryPicker`.
struct CountryField: View {
    var label: String = L("Country")
    let code: String
    var key: String? = nil
    var hint: String? = nil
    var form: FormState? = nil
    /// The tile's mark (a Lucide name).
    var icon: String? = nil
    let onPick: (String) -> Void

    @State private var picking = false

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, icon: icon, picks: true) {
            Button { picking = true } label: {
                HStack(spacing: 8) {
                    if !code.isEmpty { Text(PhoneText.flag(code)) }
                    Text(CountryPicker.name(code) ?? L("Choose")).foregroundStyle(code.isEmpty ? Theme.inkSoft : Theme.inkStrong).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .fieldChrome(invalid: key.flatMap { form?.error($0) } != nil)
            }
            .buttonStyle(.plain)
            .opensOnTileTap { picking = true }
        }
        .sheet(isPresented: $picking) {
            CountryPicker(selection: code) { picked in
                if let key { form?.clear(key) }
                onPick(picked)
            }
        }
    }
}
