//
//  Forms.swift
//  PawMiawNegocios
//
//  Every form fails the same way (the form error standard): each invalid
//  field is marked (red border and its sentence), one toast says what to fix,
//  and the form scrolls to the FIRST invalid field.
//
//      @StateObject private var form = FormState()
//      …
//      PMTextField(L("Name"), text: $name, key: "name", form: form)
//      …
//      guard form.check([("name", name.nonEmpty == nil ? L("Write the client's name.") : nil)]) else { return }
//      do { … } catch { form.apply(error, known: ["name": "name"]) }
//
//  A ProviderModal given the form scrolls for it; a page wraps its fields in
//  `FormScroll(form:)`.
//

import Observation
import SwiftUI

/// Observed both ways: the page that owns it (`@StateObject`) and, through Observation, every
/// field that reads an error from a plain `form:` — a field isn't redrawn with its page when
/// nothing else it was given changed, so it has to hear the form itself.
@MainActor
final class FormState: ObservableObject, Observable {
    private let registrar = ObservationRegistrar()
    private var storedErrors: [String: String] = [:]
    var errors: [String: String] {
        get {
            registrar.access(self, keyPath: \.errors)
            return storedErrors
        }
        set {
            objectWillChange.send()
            registrar.withMutation(of: self, keyPath: \.errors) { storedErrors = newValue }
        }
    }
    /// Setting it scrolls there every time, also to the field it already pointed at.
    @Published var scrollTarget: String? { didSet { if scrollTarget != nil { scrollRequest += 1 } } }
    @Published private(set) var scrollRequest = 0

    func error(_ key: String) -> String? { errors[key] }
    func clear(_ key: String) { if errors[key] != nil { errors[key] = nil } }

    /// Runs the rules in the order the fields appear; false (with toast and scroll) when any fails.
    func check(_ rules: [(String, String?)]) -> Bool {
        var found: [String: String] = [:]
        var first: String?
        for (key, message) in rules {
            guard let message else { continue }
            if found[key] == nil { found[key] = message }
            if first == nil { first = key }
        }
        errors = found
        guard let first else { return true }
        Toast.error(found.count == 1 ? (found[first] ?? "") : LF("Check the %d marked fields.", found.count))
        scrollTarget = first
        return false
    }

    /// Back to a field after a question ("Change the time"): marked and scrolled to, nothing toasted.
    func point(_ key: String, _ message: String) {
        errors = [key: message]
        scrollTarget = key
    }

    /// A refused save: the server's sentence for each field it named, under
    /// the form's own key (`known` maps the request's name to the form's key).
    /// Returns true when it placed at least one; the toast says the first.
    @discardableResult
    func apply(_ error: Error, known: [String: String] = [:]) -> Bool {
        guard let api = error as? APIError, !api.fields.isEmpty else {
            Toast.error(error)
            return false
        }
        var placed: [String: String] = [:]
        var firstKey: String?
        for (path, sentence) in api.fields.sorted(by: { $0.key < $1.key }) {
            let key = known[path] ?? known.first(where: { path.hasPrefix($0.key + ".") })?.value
            if let key, placed[key] == nil {
                placed[key] = sentence
                if firstKey == nil { firstKey = key }
            }
        }
        Toast.error(api.message)
        guard let first = firstKey else { return false }
        errors = placed
        scrollTarget = first
        return true
    }
}

/// Scrolls to a form's first invalid field when it fails.
struct FormScroll<Content: View>: View {
    @ObservedObject var form: FormState
    @ViewBuilder let content: () -> Content

    var body: some View {
        ScrollViewReader { proxy in
            content()
                .onChange(of: form.scrollRequest) { _, _ in
                    guard let target = form.scrollTarget else { return }
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(target, anchor: .center) }
                }
        }
    }
}

/// A field's label (web `Label`, §6.5): 14 medium, sentence case, "(optional)" after it; with
/// `caps` the Store/Inventory/Pharmacy modals' `FieldLabel` — 12 bold uppercase tracked 0.12em,
/// grey, "· optional" in normal case. The required mark is coral.
struct FieldLabel: View {
    let title: String
    var caps: Bool = false
    var required: Bool = false
    var optional: Bool = false

    init(_ title: String, caps: Bool = false, required: Bool = false, optional: Bool = false) {
        self.title = title
        self.caps = caps
        self.required = required
        self.optional = optional
    }

    var body: some View {
        HStack(spacing: 4) {
            if caps {
                Text(title.uppercased()).font(.brandText(12, weight: .bold)).tracking(12 * 0.12).foregroundStyle(Theme.inkSoft)
            } else {
                Text(title).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.inkStrong)
            }
            if required { Text("*").font(.brandText(caps ? 12 : 14, weight: .bold)).foregroundStyle(Theme.destructive) }
            if optional {
                if caps {
                    Text("· \(L("optional"))").font(.brandText(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                } else {
                    Text(L("(optional)")).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What is wrong with a field, under it: the alert mark and the sentence, in red. Every field, choice and
/// section of a form says it with this.
struct FieldError: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        HStack(alignment: .top, spacing: 5) {
            Glyph("circle-alert", size: 14).padding(.top, 1.5)
            Text(text).font(Theme.text(13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.coralText)
        .accessibilityElement(children: .combine)
    }
}

/// What the chromed control inside a `FormField` tells its tile: that it is there (once), and
/// whether it is focused, invalid or several lines.
struct FormTileReport: Equatable {
    var controls = 0
    var focused = false
    var invalid = false
    var multiline = false
}

struct FormTileReportKey: PreferenceKey {
    static let defaultValue = FormTileReport()
    static func reduce(value: inout FormTileReport, nextValue: () -> FormTileReport) {
        let next = nextValue()
        value.controls += next.controls
        value.focused = value.focused || next.focused
        value.invalid = value.invalid || next.invalid
        value.multiline = value.multiline || next.multiline
    }
}

private struct FormTileActiveKey: EnvironmentKey { static let defaultValue = false }
private struct FormTileFocusKey: EnvironmentKey { static let defaultValue = 0 }

extension EnvironmentValues {
    /// The control is drawn inside a `FormField` tile: the tile has the border, the control none.
    var formTileActive: Bool {
        get { self[FormTileActiveKey.self] }
        set { self[FormTileActiveKey.self] = newValue }
    }
    /// Counts taps on the tile around the control: a text box takes the focus on each.
    var formTileFocusRequest: Int {
        get { self[FormTileFocusKey.self] }
        set { self[FormTileFocusKey.self] = newValue }
    }
}

/// A field (web `FormField`, form-kit.css `.form-tile`). Around ONE input (anything drawn with
/// `.fieldChrome()`: a text box, a menu, a date) it is a tile: a 2 pt grey border, 16 corners.
/// With a mark in a hue chip at the left (`icon`, `hue`) the name is inside it (12 semibold, grey)
/// above the value (15 bold), at least 64 tall. Without a mark it is the plain field: the name
/// above the box (`FieldLabel`: a red * when required, "(optional)"), the value alone in it, at
/// least 52 tall (the owner, 15 Dec 2026: a name squeezed in a box without a mark looked unfinished).
/// A `suffix` after the value ("MXN", "kg"); the arrow of a field that opens a list (`picks`). A tap anywhere in it types in the box. Focused:
/// a mango edge and ring; invalid: coral. Around anything else (chips, cards, several boxes) the
/// name stays above it, as before; `below: true` puts those inside the tile too, under the name.
/// The error and the hint both show under it.
struct FormField<Control: View>: View {
    let label: String
    var key: String? = nil
    var hint: String? = nil
    var form: FormState? = nil
    var optional: Bool = false
    var caps: Bool = false
    var required: Bool = false
    var strongHint: Bool = false
    /// What the control itself can't accept (an amount that can't be read): said before the form's error.
    var problem: String? = nil
    /// The mark at the tile's left (a Lucide name) and its hue (the block's when not given).
    var icon: String? = nil
    var hue: Hue? = nil
    /// After the value: "MXN", "kg".
    var suffix: String? = nil
    /// It opens a list or a calendar: the tile shows the arrow.
    var picks: Bool = false
    /// Several controls (chips, a stepper) inside the tile, under its name.
    var below: Bool = false
    /// The menu the field opens: laid over the whole tile, so its mark, its name and its arrow open it too.
    var menu: AnyView? = nil
    @ViewBuilder let control: () -> Control

    @State private var report = FormTileReport()
    @State private var focusRequest = 0
    @Environment(\.formHue) private var blockHue

    init(label: String, key: String? = nil, hint: String? = nil, form: FormState? = nil, optional: Bool = false, caps: Bool = false,
         required: Bool = false, strongHint: Bool = false, problem: String? = nil, icon: String? = nil, hue: Hue? = nil,
         suffix: String? = nil, picks: Bool = false, below: Bool = false, menu: AnyView? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.label = label
        self.key = key
        self.hint = hint
        self.form = form
        self.optional = optional
        self.caps = caps
        self.required = required
        self.strongHint = strongHint
        self.problem = problem
        self.icon = icon
        self.hue = hue
        self.suffix = suffix
        self.picks = picks
        self.below = below
        self.menu = menu
        self.control = control
    }

    private var error: String? { problem ?? key.flatMap { form?.error($0) } }
    /// One input inside: it is the tile's value.
    private var tiled: Bool { !below && report.controls == 1 }
    private var framed: Bool { tiled || below }
    /// The name inside the tile: beside its mark, or over several controls (`below`). Otherwise above it.
    private var labelInside: Bool { below || (tiled && icon?.nonEmpty != nil) }
    private var invalid: Bool { error != nil || report.invalid }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !labelInside, !label.isEmpty {
                FieldLabel(label, caps: caps, required: required, optional: optional).padding(.bottom, caps ? 0 : 2)
            }
            tile.overlay { menu }
            if let error { FieldError(error) }
            if let hint = hint?.nonEmpty {
                Text(hint)
                    .font(Theme.text(strongHint ? 14 : 12, weight: strongHint ? .semibold : .regular))
                    .foregroundStyle(strongHint ? Theme.inkStrong : Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .id(key ?? label)
    }

    private var tile: some View {
        let mark = framed ? icon?.nonEmpty : nil
        return HStack(alignment: tiled && !report.multiline ? .center : .top, spacing: 12) {
            if let mark, tiled { FormMark(mark, hue: hue ?? blockHue ?? .sky) }
            VStack(alignment: .leading, spacing: below ? 12 : 3) {
                if labelInside {
                    HStack(spacing: 12) {
                        if let mark, below { FormMark(mark, hue: hue ?? blockHue ?? .sky) }
                        tileLabel
                    }
                }
                control()
                    .environment(\.formTileActive, tiled)
                    .environment(\.formTileFocusRequest, focusRequest)
                    .onPreferenceChange(FormTileReportKey.self) { report = $0 }
                    .transformPreference(FormTileReportKey.self) { $0 = FormTileReport() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if tiled, let suffix = suffix?.nonEmpty {
                Text(suffix).font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkSoft).padding(.top, labelInside ? 14 : 0)
            }
            if tiled && picks {
                Glyph("chevron-down", size: 16).foregroundStyle(Theme.inkSoft).padding(.top, labelInside ? 14 : 0)
            }
        }
        .padding(.leading, framed ? (tiled && mark != nil ? 12 : (below ? 12 : 16)) : 0)
        .padding(.trailing, framed ? (below ? 12 : 14) : 0)
        .padding(.vertical, framed ? (below ? 12 : 10) : 0)
        .frame(maxWidth: .infinity, minHeight: tiled ? (report.multiline ? 112 : (labelInside ? 64 : 52)) : nil, alignment: .leading)
        .background(framed ? AnyShapeStyle(invalid ? Theme.coralWash : Theme.inputFill) : AnyShapeStyle(Color.clear), in: shape)
        .overlay {
            if framed {
                shape.strokeBorder(invalid ? Theme.destructive : (report.focused ? Theme.mango : Theme.borderSoft), lineWidth: Theme.borderWidth)
            }
        }
        .overlay {
            if framed && (report.focused || invalid) {
                shape.inset(by: -3).strokeBorder(invalid ? Theme.destructive.opacity(0.2) : Theme.mango.opacity(0.5), lineWidth: Theme.borderWidth)
            }
        }
        .contentShape(shape)
        // A tap anywhere on a tile reaches its box (types in it, opens its calendar); elsewhere only the controls answer.
        .gesture(TapGesture().onEnded { focusRequest += 1 }, including: tiled ? .all : .subviews)
        .animation(.easeOut(duration: 0.16), value: report.focused)
    }

    private var tileLabel: some View {
        let name = caps
            ? Text(label.uppercased()).font(.brandText(11, weight: .bold)).tracking(11 * 0.12)
            : Text(label).font(Theme.text(12, weight: .semibold))
        return (name.foregroundColor(Theme.inkSoft)
            + Text(required ? " *" : "").font(Theme.text(12, weight: .bold)).foregroundColor(Theme.destructive)
            + Text(optional ? " · \(L("optional"))" : "").font(Theme.text(12)).foregroundColor(Theme.inkSoft))
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The field chrome (web `Input`). Alone: 48 pt, 16 corners, a 2 pt grey border; on focus the
/// border turns mango with a 3 pt mango ring; invalid is coral with a coral ring; text 16,
/// multiline from 112 tall. Inside a `FormField` it is that tile's value: no border of its own,
/// 15 bold, and it tells the tile when it is focused or invalid.
struct FieldChrome: ViewModifier {
    var invalid: Bool
    var multiline: Bool = false
    @FocusState private var focused: Bool
    @Environment(\.formTileActive) private var inTile
    @Environment(\.formTileFocusRequest) private var focusRequest

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous) }

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .font(inTile ? Theme.text(15, weight: .bold) : Theme.bodyFont)
            .foregroundStyle(Theme.inkStrong)
            .padding(.horizontal, inTile ? 0 : 16)
            .padding(.vertical, multiline && !inTile ? 12 : 0)
            .frame(minHeight: inTile ? (multiline ? 72 : 24) : (multiline ? 112 : 48), alignment: multiline ? .topLeading : .leading)
            .background(inTile ? Color.clear : invalid ? Theme.coralWash : Theme.inputFill, in: shape)
            .overlay {
                if !inTile {
                    shape.strokeBorder(invalid ? Theme.destructive : (focused ? Theme.mango : Theme.borderSoft), lineWidth: Theme.borderWidth)
                }
            }
            .overlay {
                if !inTile && (focused || invalid) {
                    shape.inset(by: -3).strokeBorder(invalid ? Theme.destructive.opacity(0.2) : Theme.mango.opacity(0.5), lineWidth: Theme.borderWidth)
                }
            }
            .animation(.easeOut(duration: 0.18), value: focused)
            .onChange(of: focusRequest) { _, _ in if inTile { focused = true } }
            .preference(key: FormTileReportKey.self, value: FormTileReport(controls: 1, focused: focused, invalid: invalid, multiline: multiline))
    }
}

extension View {
    func fieldChrome(invalid: Bool = false, multiline: Bool = false) -> some View {
        modifier(FieldChrome(invalid: invalid, multiline: multiline))
    }
}

/// A text field under its label. `caps`/`required`: the Store/Inventory/Pharmacy modals'
/// uppercase label. `number`: a quantity box — bold and tabular (18 for a count or a delivery,
/// 16 with `.plain`), the number pad, a unit after it (`suffix`).
struct PMTextField: View {
    enum Number { case none, large, plain }

    let label: String
    @Binding var text: String
    var key: String? = nil
    var form: FormState? = nil
    var prompt: String? = nil
    var hint: String? = nil
    var keyboard: UIKeyboardType = .default
    var capitalization: TextInputAutocapitalization = .sentences
    var optional: Bool = false
    var multiline: Bool = false
    var secure: Bool = false
    var caps: Bool = false
    var required: Bool = false
    var strongHint: Bool = false
    var number: Number = .none
    var suffix: String? = nil
    /// Lines a multiline box shows before it scrolls (3…8 unless told).
    var lines: ClosedRange<Int> = 3...8
    /// The tile's mark (a Lucide name) and its hue.
    var icon: String? = nil
    var hue: Hue? = nil

    init(_ label: String, text: Binding<String>, key: String? = nil, form: FormState? = nil, prompt: String? = nil, hint: String? = nil, keyboard: UIKeyboardType = .default, capitalization: TextInputAutocapitalization = .sentences, optional: Bool = false, multiline: Bool = false, secure: Bool = false, caps: Bool = false, required: Bool = false, strongHint: Bool = false, number: Number = .none, suffix: String? = nil, lines: ClosedRange<Int> = 3...8, icon: String? = nil, hue: Hue? = nil) {
        self.label = label
        self._text = text
        self.key = key
        self.form = form
        self.prompt = prompt
        self.hint = hint
        self.keyboard = keyboard
        self.capitalization = capitalization
        self.optional = optional
        self.multiline = multiline
        self.secure = secure
        self.caps = caps
        self.required = required
        self.strongHint = strongHint
        self.number = number
        self.suffix = suffix
        self.lines = lines
        self.icon = icon
        self.hue = hue
    }

    private var invalid: Bool { key.flatMap { form?.error($0) } != nil }

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional, caps: caps, required: required, strongHint: strongHint,
                  icon: icon, hue: hue, suffix: number == .none ? suffix : nil) {
            Group {
                if number != .none {
                    HStack(spacing: 6) {
                        TextField(prompt ?? "0", text: $text)
                            .accessibilityLabel(label)
                            .keyboardType(keyboard == .default ? .numberPad : keyboard)
                            .font(Theme.text(number == .large ? 18 : 16, weight: .bold))
                            .monospacedDigit()
                        if let suffix { Text(suffix).font(Theme.text(12)).foregroundStyle(Theme.inkSoft) }
                    }
                } else if secure {
                    SecureField(prompt ?? "", text: $text).accessibilityLabel(label)
                } else if multiline {
                    TextField(prompt ?? "", text: $text, axis: .vertical).lineLimit(lines).accessibilityLabel(label)
                } else {
                    TextField(prompt ?? "", text: $text).accessibilityLabel(label)
                }
            }
            .keyboardType(number != .none ? (keyboard == .default ? .numberPad : keyboard) : keyboard)
            .textInputAutocapitalization(keyboard == .emailAddress ? .never : capitalization)
            .autocorrectionDisabled(keyboard == .emailAddress || keyboard == .phonePad)
            .fieldChrome(invalid: invalid, multiline: multiline)
            .onChange(of: text) { _, _ in if let key { form?.clear(key) } }
        }
    }
}

/// An amount in the business's currency, typed as text and read as cents.
struct MoneyField: View {
    let label: String
    @Binding var cents: Int?
    var key: String? = nil
    var form: FormState? = nil
    var hint: String? = nil
    var optional: Bool = false
    var required: Bool = false
    /// The Store / Inventory / Pharmacy small-caps label.
    var caps: Bool = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    @FocusState private var typing: Bool
    /// The currency after the amount, when it isn't the business's saved one (setup's choice).
    var currency: String? = nil
    /// The tile's mark; the price question's banknote unless told.
    var icon: String? = nil
    @State private var text = ""

    private var unreadable: Bool { Money.read(text) == .unreadable }

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional, caps: caps, required: required, problem: unreadable ? Money.unreadableMessage : nil,
                  icon: icon, suffix: currency ?? Workspace.shared.currency) {
            HStack(spacing: 6) {
                Text(Money.symbol(for: currency)).foregroundStyle(Theme.inkSoft)
                TextField("0.00", text: $text).keyboardType(.decimalPad).focused($typing).accessibilityLabel(label)
                if typing {
                    PMButton(L("Done"), variant: .outline, size: .small) { typing = false }.fixedSize()
                }
            }
            .fieldChrome(invalid: unreadable || key.flatMap { form?.error($0) } != nil)
        }
        .readsAmount($text, into: $cents, typing: typing) { if let key { form?.clear(key) } }
    }
}

/// A money box's text and its cents, for every box that takes an amount. Text that can't be read
/// gives no cents — and tells the sheet around it (`unreadableAmounts`), so an optional price is
/// never saved as "no price" because of how it was typed.
private struct ReadsAmount: ViewModifier {
    @Binding var text: String
    @Binding var cents: Int?
    let typing: Bool
    let onEdit: () -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { if text.isEmpty, let cents { text = Money.input(cents) } }
            // An amount set by code (a total, a suggested price) shows; typing never loops back here.
            .onChange(of: cents) { _, value in
                if Money.parse(text) != value { text = Money.input(value) }
            }
            .onChange(of: text) { _, value in
                let read = Money.parse(value)
                if read != cents { cents = read }
                onEdit()
            }
            .onChange(of: typing) { _, now in if !now { text = Money.tidy(text) } }
            .preference(key: UnreadableAmounts.self, value: Money.read(text) == .unreadable)
    }
}

struct UnreadableAmounts: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = nextValue() || value }
}

extension View {
    func readsAmount(_ text: Binding<String>, into cents: Binding<Int?>, typing: Bool, onEdit: @escaping () -> Void) -> some View {
        modifier(ReadsAmount(text: text, cents: cents, typing: typing, onEdit: onEdit))
    }
}

/// A row with a label and a switch: the web's `FormToggle` (FormKit.swift) — the whole tile is the
/// switch, washed in its hue once on, with an optional mark.
struct ToggleRow: View {
    let title: String
    var subtitle: String? = nil
    @Binding var isOn: Bool
    var icon: String? = nil
    var hue: Hue? = nil

    var body: some View {
        FormToggle(title, detail: subtitle, icon: icon, hue: hue, isOn: $isOn)
    }
}

/// A choice among a few values drawn as `FormChoice` cards (web `FormChoices`). `.stack` (the
/// modal's yes/no rows): the cards on the form's grid. `.tiles` (web `PetSexButton`, the kg/lb
/// buttons): the cards side by side, each with its mark.
struct ChoiceCards<Value: Hashable>: View {
    enum Layout { case stack, tiles }
    let options: [(value: Value, title: String, subtitle: String?)]
    @Binding var selection: Value
    var layout: Layout = .stack
    /// `.tiles`: each option's icon, in order.
    var icons: [String?] = []

    init(options: [(value: Value, title: String, subtitle: String?)], selection: Binding<Value>) {
        self.options = options
        self._selection = selection
    }

    /// Tiles side by side, each with an optional icon.
    init(tiles: [(value: Value, title: String, icon: String?)], selection: Binding<Value>) {
        self.options = tiles.map { (value: $0.value, title: $0.title, subtitle: nil) }
        self.icons = tiles.map(\.icon)
        self._selection = selection
        self.layout = .tiles
    }

    var body: some View {
        if layout == .tiles { tileRow } else { stack }
    }

    private var tileRow: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                FormChoice(title: option.title, icon: icons.indices.contains(index) ? icons[index] : nil,
                           selected: option.value == selection) { selection = option.value }.over()
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var stack: some View {
        OptionCards(
            options: options.map { OptionCard($0.value, title: $0.title, description: $0.subtitle, icon: nil, accent: Theme.aqua) },
            selection: $selection
        )
    }
}

/// A picker drawn as a field (menu of options): the tile with the arrow (`picks`).
/// `none`: the "nothing chosen" entry, first in the menu and shown soft in the tile, like the web's
/// empty `<option value="">` ("Choose the prescription"). `unavailable`: options shown but not
/// choosable, each with why under its title (the one chosen stays choosable). `problem`: what is
/// wrong with the choice, in coral under the tile.
struct MenuField<Value: Hashable>: View {
    let label: String
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    var key: String? = nil
    var form: FormState? = nil
    var optional: Bool = false

    var required: Bool = false
    /// The tile's mark (a Lucide name) and its hue.
    var icon: String? = nil
    var hue: Hue? = nil
    var hint: String? = nil
    var none: (value: Value, title: String)? = nil
    var unavailable: [Value: String] = [:]
    var problem: String? = nil
    /// The options under headings, in this order ("Does this service", "Others on the team"); none: one plain list.
    var sections: [(title: String, values: [Value])] = []
    /// A second line under an option (a person's title).
    var details: [Value: String] = [:]

    @Environment(\.isEnabled) private var isEnabled

    private func pick(_ value: Value) {
        selection = value
        if let key { form?.clear(key) }
    }

    private var shown: String? { options.first(where: { $0.value == selection })?.title }

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional, required: required, problem: problem, icon: icon, hue: hue, picks: true,
                  menu: AnyView(menu)) {
            Text(shown ?? none?.title ?? L("Choose"))
                .foregroundStyle(shown == nil || !isEnabled ? Theme.inkSoft : Theme.inkStrong)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fieldChrome(invalid: problem != nil || key.flatMap { form?.error($0) } != nil)
                .accessibilityHidden(true)
        }
    }

    private var menu: some View {
        Menu {
            if let none {
                Button(none.title) { pick(none.value) }
                Divider()
            }
            if sections.isEmpty {
                rows(options)
            } else {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    Section(section.title) { rows(options.filter { section.values.contains($0.value) }) }
                }
            }
        } label: {
            FormMenuArea()
        }
        .accessibilityLabel(label)
        .accessibilityValue(shown ?? none?.title ?? L("Choose"))
    }

    private func rows(_ options: [(value: Value, title: String)]) -> some View {
        ForEach(options, id: \.value) { option in
            if let reason = unavailable[option.value]?.nonEmpty, option.value != selection {
                Button {} label: { Text(option.title); Text(reason) }
                    .disabled(true)
            } else {
                Button { pick(option.value) } label: {
                    Text(option.title)
                    if let detail = details[option.value]?.nonEmpty { Text(detail) }
                }
            }
        }
    }
}

/// The label of a menu laid over a whole tile: nothing to see, all of it to tap.
struct FormMenuArea: View {
    var body: some View {
        Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
    }
}

/// The web's switch (ui/switch.tsx): a 32 × 18 track, emerald when on, grey
/// when off, a white 16 thumb.
struct PMSwitchStyle: ToggleStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 16) {
            configuration.label
            Spacer(minLength: 0)
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? Theme.switchOn : Theme.switchOff)
                    .frame(width: 32, height: 18.4)
                Circle().fill(.white).frame(width: 16, height: 16).padding(.horizontal, 1.2)
                    .shadow(color: .black.opacity(0.15), radius: 1, y: 0.5)
            }
            .opacity(isEnabled ? 1 : 0.5)
        }
        .contentShape(Rectangle())
        .onTapGesture { if isEnabled { withAnimation(.easeOut(duration: 0.18)) { configuration.isOn.toggle() } } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(configuration.isOn ? L("On") : L("Off"))
    }
}
