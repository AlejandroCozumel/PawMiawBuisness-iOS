//
//  FormKit.swift
//  PawMiawNegocios
//
//  What goes inside a sheet (web form-kit.tsx / form-kit.css). Every sheet is
//  made of these and draws none of its own:
//
//    FormFlow      the body: one gap between its blocks, a hairline between them
//    FormBlock     one question (who, what, when…): its colour and icon, its title, its answers
//    FormGrid      equal columns, as many as fit (one on a phone)
//    FormField     a field as a tile (Forms.swift): its mark, its name inside, its value
//    FormChoices   one of several as cards (or several of them, `Set` selection)
//    FormToggle    on or off (ToggleRow draws through it)
//    FormFacts     what is already known, only to read
//    FormNotice    something to know, to check, wrong, or done
//    PetTile       a pet to choose, as a portrait
//    FormPhoto / FormPhotos (FormPhoto.swift), PhoneField, DayPicker, TimePicker
//
//  A question keeps its colour everywhere; `hue` is only for a choice that has
//  its own (a kind of room, a sex).
//

import SwiftUI

// MARK: - Questions

/// Each question has one colour and one icon in every sheet (web `FORM_QUESTIONS`).
/// The icons are the web's Lucide ones, drawn by `Glyph`.
enum FormQuestion: String, CaseIterable {
    case who, contact, what, when, `where`, staff, health, price, stock, save, settings, notes

    var hue: Hue {
        switch self {
        case .who, .contact: .sky
        case .what: .lavender
        case .when: .butter
        case .where, .stock: .mint
        case .staff, .health: .teal
        case .price: .peach
        case .save, .settings: .periwinkle
        case .notes: .grey
        }
    }

    var icon: String {
        switch self {
        case .who: "user-round"
        case .contact: "phone"
        case .what: "clipboard-list"
        case .when: "calendar-days"
        case .where: "map-pin"
        case .staff: "user-round-check"
        case .health: "stethoscope"
        case .price: "banknote"
        case .stock: "package"
        case .save: "check"
        case .settings: "settings-2"
        case .notes: "notebook-pen"
        }
    }

    /// The question an older section's icon stands for, to give it that colour.
    static func guess(icon: String?) -> FormQuestion? {
        switch icon {
        case "user-round", "users-round", "contact-round", "person", "person.fill", "person.2", "user-round-plus": .who
        case "phone", "mail", "message-square-text", "message-circle": .contact
        case "clipboard-list", "file-text", "receipt-text", "list", "zap", "scissors": .what
        case "calendar-days", "calendar-range", "calendar", "clock-3", "clock", "repeat", "history": .when
        case "map-pin", "house", "door-open", "earth", "building-2": .where
        case "user-round-check", "users": .staff
        case "stethoscope", "paw-print", "scale", "heart-pulse", "syringe", "pill": .health
        case "circle-dollar-sign", "banknote", "wallet", "credit-card": .price
        case "package", "boxes": .stock
        case "lock", "settings-2", "link-2", "shield": .settings
        case "notebook-pen", "paperclip", "sticky-note": .notes
        default: nil
        }
    }
}

// MARK: - The mark

/// The colour mark (web `.form-mark`): a 40 pt rounded chip washed in the hue at 30%, the icon in
/// the hue's ink (ink-strong in dark). A question's, a field's and a choice's are the same.
/// A choice may wear a face instead: an `emoji` (a mood) on the same wash, or a `photoURL` (a
/// location's picture, web `LocationThumb`) that fills the chip; the icon shows until it loads.
struct FormMark: View {
    let icon: String
    var hue: Hue = .sky
    var size: CGFloat = 40
    var dimmed: Bool = false
    var emoji: String? = nil
    var photoURL: String? = nil
    @Environment(\.colorScheme) private var scheme

    init(_ icon: String, hue: Hue = .sky, size: CGFloat = 40, dimmed: Bool = false, emoji: String? = nil, photoURL: String? = nil) {
        self.icon = icon
        self.hue = hue
        self.size = size
        self.dimmed = dimmed
        self.emoji = emoji
        self.photoURL = photoURL
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous) }

    var body: some View {
        ZStack {
            if let emoji = emoji?.nonEmpty {
                Text(emoji).font(.system(size: size * 0.52)).saturation(dimmed ? 0 : 1)
            } else {
                Glyph(icon, size: size * 0.46)
                    .foregroundStyle(dimmed ? Theme.inkSoft : (scheme == .dark ? Theme.inkStrong : hue.ink))
            }
            if let url = APIConfig.assetURL(photoURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill().saturation(dimmed ? 0 : 1) }
                }
                .frame(width: size, height: size)
                .clipShape(shape)
            }
        }
        .frame(width: size, height: size)
        .background(dimmed ? AnyShapeStyle(Theme.wash(Hue.grey.color, 30)) : AnyShapeStyle(Theme.wash(hue.color, 30)), in: shape)
        .opacity(dimmed ? 0.6 : 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Flow, block, grid

/// The body of a sheet (web `FormFlow`): its blocks 24 apart with a hairline between them.
struct FormFlow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    init(@ViewBuilder content: @escaping () -> Content) {
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Group(subviews: content()) { parts in
                ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                    if index > 0 { StitchedDivider() }
                    part
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // The flow draws the rules: a `ModalSection` in it leaves out its own.
        .environment(\.inFormFlow, true)
    }
}

private struct InFormFlowKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// Inside a `FormFlow`, which rules its blocks apart itself.
    var inFormFlow: Bool {
        get { self[InFormFlowKey.self] }
        set { self[InFormFlowKey.self] = newValue }
    }
}

/// One question of a sheet (web `FormBlock`): the hue chip with its icon, the title (Fredoka 20) and
/// its hint, an `action` at the end of the title row (a photo, "Change"), and the answers under it,
/// 12 apart. Where the block is 736 pt wide or more (an iPad), the title stands in a 176 pt column
/// beside the answers, like the web's container query.
struct FormBlock<Action: View, Content: View>: View {
    var question: FormQuestion? = nil
    var hue: Hue? = nil
    let title: String
    var hint: String? = nil
    var systemImage: String? = nil
    var required: Bool = false
    let action: Action
    let content: Content

    @State private var wide = false
    @Environment(\.drawerHeadings) private var said

    init(question: FormQuestion? = nil, hue: Hue? = nil, title: String, hint: String? = nil, systemImage: String? = nil, required: Bool = false,
         @ViewBuilder action: () -> Action, @ViewBuilder content: () -> Content) {
        self.question = question
        self.hue = hue
        self.title = title
        self.hint = hint
        self.systemImage = systemImage
        self.required = required
        self.action = action()
        self.content = content()
    }

    /// The block's colour: its question's, else the one given, else grey.
    var shownHue: Hue { question?.hue ?? hue ?? .grey }
    private var mark: String? { systemImage?.nonEmpty ?? question?.icon }
    /// Wider than the web's 46rem: the title goes beside the answers.
    static var sideBySide: CGFloat { 736 }

    /// The drawer's title or its step already says it: not twice.
    private var repeats: Bool { Action.self == EmptyView.self && hint?.nonEmpty == nil && said.contains(title) }

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
        layout {
            if !repeats {
                head
                    .frame(width: wide ? 176 : nil, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 12) { content }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= Self.sideBySide } action: { wide = $0 }
        .environment(\.formHue, shownHue)
    }

    private var head: some View {
        let layout = wide ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            if let mark { FormMark(mark, hue: shownHue) }
            VStack(alignment: .leading, spacing: 2.5) {
                (Text(title).foregroundColor(Theme.inkStrong) + Text(required ? " *" : "").foregroundColor(Theme.destructive))
                    .font(.brandHeading(20, relativeTo: .title3))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if let hint = hint?.nonEmpty {
                    Text(hint).font(Theme.text(12.8)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: wide ? nil : .infinity, alignment: .leading)
            action
        }
    }
}

extension FormBlock where Action == EmptyView {
    init(question: FormQuestion? = nil, hue: Hue? = nil, title: String, hint: String? = nil, systemImage: String? = nil, required: Bool = false,
         @ViewBuilder content: () -> Content) {
        self.init(question: question, hue: hue, title: title, hint: hint, systemImage: systemImage, required: required, action: { EmptyView() }, content: content)
    }
}

/// The hue of the block a piece sits in: a field or a photo without its own takes it.
private struct FormHueKey: EnvironmentKey {
    static let defaultValue: Hue? = nil
}

private struct DrawerHeadingsKey: EnvironmentKey {
    static let defaultValue: Set<String> = []
}

extension EnvironmentValues {
    /// What a drawer's header already says (its title, its step): a block of the same name shows no head.
    var drawerHeadings: Set<String> {
        get { self[DrawerHeadingsKey.self] }
        set { self[DrawerHeadingsKey.self] = newValue }
    }

    var formHue: Hue? {
        get { self[FormHueKey.self] }
        set { self[FormHueKey.self] = newValue }
    }
}

/// Fields side by side (web `FormGrid`): equal columns at least 208 pt wide, as many as fit; one
/// column on a phone. 12 between them both ways.
struct FormGrid<Content: View>: View {
    var minimum: CGFloat = 208
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(minimum: CGFloat = 208, @ViewBuilder content: @escaping () -> Content) {
        self.minimum = minimum
        self.content = content
    }

    var body: some View {
        FilledGrid(minimum: sizeClass == .compact ? .infinity : minimum) { content() }
    }
}

// MARK: - Choices

/// The tick of a chosen card (web `ChoiceTick`): a 24 circle, PAW Blue with a white edge and a
/// check when on, a grey ring when off.
struct ChoiceTick: View {
    let on: Bool
    var invalid: Bool = false

    var body: some View {
        ZStack {
            Circle().fill(on ? Theme.blue : Theme.surface)
            Circle().strokeBorder(on ? Theme.surface : (invalid ? Theme.destructive : Theme.borderStrong), lineWidth: Theme.borderWidth)
            if on { Glyph("check", size: 14).foregroundStyle(Theme.onBlue) }
        }
        .frame(width: 24, height: 24)
        .accessibilityHidden(true)
    }
}

/// One of several as a card (web `FormChoice`): its mark, a Fredoka title, a line under it and the
/// tick; chosen = a PAW Blue edge on its hue at 12%. A card that can't be chosen is dashed on the
/// muted ground, its mark grey, and says why in its footer. Only a card with a footer has the
/// footer's row (`FormChoices` gives one only when there is something to say).
struct FormChoice<Footer: View>: View {
    let title: String
    var detail: String? = nil
    var icon: String? = nil
    /// A face for the mark instead of the icon (a mood's emoji), or a photo that fills it (a location's).
    var emoji: String? = nil
    var photoURL: String? = nil
    var hue: Hue? = nil
    var badge: String? = nil
    let selected: Bool
    var multiple: Bool = false
    var disabled: Bool = false
    var invalid: Bool = false
    /// The mark over the title, for several side by side on a phone (the words get the whole card).
    var markOver: Bool = false
    /// Under a hairline: a price, whether it is free, why it can't be chosen.
    let footer: Footer
    let onSelect: () -> Void
    @Environment(\.formHue) private var blockHue

    init(title: String, detail: String? = nil, icon: String? = nil, emoji: String? = nil, photoURL: String? = nil, hue: Hue? = nil, badge: String? = nil,
         selected: Bool, multiple: Bool = false, disabled: Bool = false, invalid: Bool = false, onSelect: @escaping () -> Void, @ViewBuilder footer: () -> Footer) {
        self.title = title
        self.detail = detail
        self.icon = icon
        self.emoji = emoji
        self.photoURL = photoURL
        self.hue = hue
        self.badge = badge
        self.selected = selected
        self.multiple = multiple
        self.disabled = disabled
        self.invalid = invalid
        self.onSelect = onSelect
        self.footer = footer()
    }

    private var shownHue: Hue { hue ?? blockHue ?? .sky }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 0) {
                if markOver, hasMark {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 0) {
                            mark
                            Spacer(minLength: 4)
                            tick
                        }
                        words
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(alignment: .center, spacing: 12) {
                        if hasMark { mark }
                        words.frame(maxWidth: .infinity, alignment: .leading)
                        tick
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                }
                if Footer.self != EmptyView.self {
                    VStack(spacing: 0) {
                        StitchedDivider()
                        HStack(spacing: 8) { footer }
                            .font(Theme.text(12, weight: .semibold))
                            .foregroundStyle(Theme.inkSoft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(disabled ? AnyShapeStyle(Theme.surfaceMuted) : selected ? AnyShapeStyle(Theme.wash(shownHue.color, 12)) : AnyShapeStyle(Theme.surface), in: shape)
            .overlay(
                shape.strokeBorder(selected ? Theme.blue : (invalid ? Theme.destructive : Theme.borderSoft),
                                   style: StrokeStyle(lineWidth: Theme.borderWidth, dash: disabled ? [5, 4] : []))
            )
            .clipShape(shape)
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .animation(.easeOut(duration: 0.16), value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var hasMark: Bool { icon?.nonEmpty != nil || emoji?.nonEmpty != nil || photoURL?.nonEmpty != nil }

    private var mark: some View {
        FormMark(icon?.nonEmpty ?? "map-pin", hue: shownHue, dimmed: disabled, emoji: emoji, photoURL: photoURL)
    }

    private var tick: some View {
        ChoiceTick(on: selected, invalid: invalid).opacity(selected || (multiple && !disabled) ? 1 : 0)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(title).font(.brandHeading(16, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                if let badge = badge?.nonEmpty { Chip(badge, color: shownHue.color, percent: 24, dot: true, size: .small) }
            }
            if let detail = detail?.nonEmpty {
                Text(detail).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// The same card with its mark over the title.
    func over() -> Self {
        var copy = self
        copy.markOver = true
        return copy
    }
}

extension FormChoice where Footer == EmptyView {
    init(title: String, detail: String? = nil, icon: String? = nil, emoji: String? = nil, photoURL: String? = nil, hue: Hue? = nil, badge: String? = nil,
         selected: Bool, multiple: Bool = false, disabled: Bool = false, invalid: Bool = false, onSelect: @escaping () -> Void) {
        self.init(title: title, detail: detail, icon: icon, emoji: emoji, photoURL: photoURL, hue: hue, badge: badge, selected: selected, multiple: multiple,
                  disabled: disabled, invalid: invalid, onSelect: onSelect, footer: { EmptyView() })
    }
}

/// Several `FormChoice` cards on the form's grid (web `FormChoices`): exactly one chosen (a
/// `Value` or `Value?` selection), or any of them (`Set<Value>`, checkboxes). Options are
/// `OptionCard`s: title, description, icon (or an emoji, or a photo), a hue (or an older accent
/// colour), a badge, a footer, and why one can't be chosen. With a `Value?` selection and
/// `allowsClear`, a second tap on the chosen card clears it (iOS only: the web's radios don't).
struct FormChoices<Value: Hashable>: View {
    private enum Mode { case one(Binding<Value?>, clears: Bool), several(Binding<Set<Value>>) }

    let options: [OptionCard<Value>]
    private let mode: Mode
    var invalid: Bool = false
    /// The narrowest a card gets before the row wraps (web 13rem).
    var minimum: CGFloat = 208
    /// One under another even where two would fit (a list of rooms with long lines).
    var stacked: Bool = false
    /// Picking moves the drawer on by itself: the chosen card shows it was chosen first, and the
    /// selection is only set after that beat (web `useSelectionConfirm`).
    var confirms: Bool = false
    @State private var confirming: Value?
    @State private var beat: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(options: [OptionCard<Value>], selection: Binding<Value?>, allowsClear: Bool = false, invalid: Bool = false, minimum: CGFloat = 208, stacked: Bool = false, confirms: Bool = false) {
        self.options = options
        self.mode = .one(selection, clears: allowsClear)
        self.invalid = invalid
        self.minimum = minimum
        self.stacked = stacked
        self.confirms = confirms
    }

    init(options: [OptionCard<Value>], selection: Binding<Value>, invalid: Bool = false, minimum: CGFloat = 208, stacked: Bool = false) {
        self.init(options: options,
                  selection: Binding<Value?>(get: { selection.wrappedValue }, set: { if let value = $0 { selection.wrappedValue = value } }),
                  invalid: invalid, minimum: minimum, stacked: stacked)
    }

    /// Checkboxes: any of them, none included.
    init(options: [OptionCard<Value>], selection: Binding<Set<Value>>, invalid: Bool = false, minimum: CGFloat = 208, stacked: Bool = false) {
        self.options = options
        self.mode = .several(selection)
        self.invalid = invalid
        self.minimum = minimum
        self.stacked = stacked
    }

    private var multiple: Bool { if case .several = mode { true } else { false } }
    private var clears: Bool { if case .one(_, true) = mode { true } else { false } }

    private func isOn(_ value: Value) -> Bool {
        if let confirming { return confirming == value }
        return switch mode {
        case .one(let binding, _): binding.wrappedValue == value
        case .several(let binding): binding.wrappedValue.contains(value)
        }
    }

    private func pick(_ value: Value) {
        guard confirms else { return set(value) }
        // The first tap counts: another card can't be picked while this one is being shown.
        guard confirming == nil else { return }
        confirming = value
        beat = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            set(value)
            // Kept until the cards have slid away, so the pick never flickers off on the way out.
            try? await Task.sleep(for: .milliseconds(1200))
            confirming = nil
        }
    }

    private func set(_ value: Value) {
        switch mode {
        case .one(let binding, let clears): binding.wrappedValue = clears && binding.wrappedValue == value ? nil : value
        case .several(let binding):
            if binding.wrappedValue.contains(value) { binding.wrappedValue.remove(value) } else { binding.wrappedValue.insert(value) }
        }
    }

    var body: some View {
        FilledGrid(minimum: stacked ? .infinity : minimum, fills: true) {
            ForEach(options) { option in
                let on = isOn(option.value)
                let reason = option.unavailableReason?.nonEmpty
                let footer = option.footer?.nonEmpty
                Group {
                    if reason != nil || footer != nil {
                        FormChoice(title: option.title, detail: option.description, icon: option.icon, emoji: option.emoji, photoURL: option.photoURL,
                                   hue: option.hue, badge: option.badge,
                                   selected: on, multiple: multiple, disabled: reason != nil && !on, invalid: invalid && !on, onSelect: { pick(option.value) }) {
                            if let reason {
                                Glyph("info", size: 13)
                                Text(reason).fixedSize(horizontal: false, vertical: true)
                            } else if let footer {
                                Text(footer)
                            }
                        }
                    } else {
                        // No footer: no empty row under a rule at the card's foot.
                        FormChoice(title: option.title, detail: option.description, icon: option.icon, emoji: option.emoji, photoURL: option.photoURL,
                                   hue: option.hue, badge: option.badge,
                                   selected: on, multiple: multiple, invalid: invalid && !on, onSelect: { pick(option.value) })
                    }
                }
                .accessibilityHint(reason ?? (on && clears ? L("Tap again to clear") : ""))
                .modifier(PickedPulse(picked: confirming == option.value, passedOver: confirming != nil && confirming != option.value, still: reduceMotion))
            }
        }
        .sensoryFeedback(.selection, trigger: confirming) { _, now in now != nil }
        .onDisappear { beat?.cancel() }
    }
}

/// The card just picked: it gives under the finger, comes back with a soft blue ring, and the others step
/// back (web `.selection-confirm-blink`). With Reduce Motion only the fading is left.
private struct PickedPulse: ViewModifier {
    let picked: Bool
    let passedOver: Bool
    let still: Bool

    func body(content: Content) -> some View {
        let radius = Theme.boxRadius + 3, blue = Theme.blue
        content
            .keyframeAnimator(initialValue: Pulse(), trigger: picked) { card, pulse in
                card
                    .overlay {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .strokeBorder(blue.opacity(picked ? pulse.ring * 0.35 : 0), lineWidth: 5)
                            .padding(-5)
                            .allowsHitTesting(false)
                    }
                    .scaleEffect(still || !picked ? 1 : pulse.scale)
            } keyframes: { _ in
                KeyframeTrack(\.scale) {
                    CubicKeyframe(0.965, duration: 0.09)
                    SpringKeyframe(1, duration: 0.34, spring: .bouncy)
                }
                KeyframeTrack(\.ring) {
                    CubicKeyframe(1, duration: 0.14)
                    CubicKeyframe(0, duration: 0.32)
                }
            }
            .opacity(passedOver ? 0.4 : 1)
            .animation(.easeOut(duration: 0.18), value: passedOver)
    }

    private struct Pulse { var scale: CGFloat = 1; var ring: CGFloat = 0 }
}

// MARK: - On or off

/// On or off (web `FormToggle`): the whole tile is the switch, washed in its hue once it is on.
/// `ToggleRow` draws through it.
struct FormToggle: View {
    let label: String
    var detail: String? = nil
    var icon: String? = nil
    var hue: Hue? = nil
    @Binding var isOn: Bool
    @Environment(\.formHue) private var blockHue
    @Environment(\.isEnabled) private var isEnabled

    init(_ label: String, detail: String? = nil, icon: String? = nil, hue: Hue? = nil, isOn: Binding<Bool>) {
        self.label = label
        self.detail = detail
        self.icon = icon
        self.hue = hue
        self._isOn = isOn
    }

    private var shownHue: Hue { hue ?? blockHue ?? .sky }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    var body: some View {
        HStack(spacing: 12) {
            if let icon = icon?.nonEmpty { FormMark(icon, hue: shownHue) }
            Toggle(isOn: $isOn) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(label).font(Theme.text(14.4, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        .fixedSize(horizontal: false, vertical: true)
                    if let detail = detail?.nonEmpty {
                        Text(detail).font(Theme.text(12)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .toggleStyle(PMSwitchStyle())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
        .background(isOn ? AnyShapeStyle(Theme.wash(shownHue.color, 12)) : AnyShapeStyle(Theme.surface), in: shape)
        .overlay(shape.strokeBorder(isOn ? AnyShapeStyle(Theme.mix(shownHue.color, 75, with: Theme.borderSoft)) : AnyShapeStyle(Theme.borderSoft), lineWidth: Theme.borderWidth))
        .opacity(isEnabled ? 1 : 0.6)
        .animation(.easeOut(duration: 0.16), value: isOn)
    }
}

// MARK: - Counts

/// A whole number with − and + (web `CountStepper` in a `FormField`): the tile with its mark and
/// name, the value (or `text(value)`, "6 visits in all") in it, the two round buttons at its end.
/// It never goes under `range`'s first or over its last; VoiceOver reads it as a stepper.
struct FormStepper: View {
    let label: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var icon: String? = "hash"
    var hue: Hue? = nil
    var hint: String? = nil
    var key: String? = nil
    var form: FormState? = nil
    var text: ((Int) -> String)? = nil

    init(_ label: String, value: Binding<Int>, in range: ClosedRange<Int>, icon: String? = "hash", hue: Hue? = nil, hint: String? = nil,
         key: String? = nil, form: FormState? = nil, text: ((Int) -> String)? = nil) {
        self.label = label
        self._value = value
        self.range = range
        self.icon = icon
        self.hue = hue
        self.hint = hint
        self.key = key
        self.form = form
        self.text = text
    }

    private var shown: String { text?(value) ?? "\(value)" }

    private func step(_ by: Int) {
        value = min(range.upperBound, max(range.lowerBound, value + by))
        if let key { form?.clear(key) }
    }

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, icon: icon, hue: hue) {
            HStack(spacing: 8) {
                Text(shown)
                    .font(Theme.text(15, weight: .bold)).monospacedDigit().foregroundStyle(Theme.inkStrong)
                    .contentTransition(.numericText())
                    .frame(maxWidth: .infinity, alignment: .leading)
                IconCircleButton(systemImage: "minus", label: L("Fewer")) { step(-1) }
                    .disabled(value <= range.lowerBound)
                IconCircleButton(systemImage: "plus", label: L("More")) { step(1) }
                    .disabled(value >= range.upperBound)
            }
            .animation(.easeOut(duration: 0.16), value: value)
            // One value in the tile: it lays out as a field's (mark, name, value).
            .preference(key: FormTileReportKey.self, value: FormTileReport(controls: 1))
            .accessibilityRepresentation {
                Stepper(label, value: Binding(get: { value }, set: { step($0 - value) }), in: range)
                    .accessibilityValue(shown)
            }
        }
    }
}

// MARK: - Facts

/// One fact to read in `FormFacts`. An empty value leaves it out. The value can be a view (web
/// `value: ReactNode`): a coloured dot before the words, a chip beside them.
struct FormFact: Identifiable {
    let label: String
    let value: String?
    var icon: String? = nil
    var hue: Hue? = nil
    /// Drawn instead of `value` (always shown).
    var content: AnyView? = nil
    var id: String { label }

    init(_ label: String, value: String?, icon: String? = nil, hue: Hue? = nil) {
        self.label = label
        self.value = value
        self.icon = icon
        self.hue = hue
    }

    /// A fact whose value is a view. Its text style is the fact's (15.2 bold); it can set its own.
    init<Value: View>(_ label: String, icon: String? = nil, hue: Hue? = nil, @ViewBuilder content: () -> Value) {
        self.label = label
        self.value = nil
        self.icon = icon
        self.hue = hue
        self.content = AnyView(content())
    }
}

/// What is already known, only to read (web `FormFacts`): a field's shape without its border, on
/// the muted ground, on the form's grid. Facts without a value are left out; none, nothing.
struct FormFacts: View {
    let items: [FormFact?]
    var minimum: CGFloat = 208
    @Environment(\.formHue) private var blockHue

    init(_ items: [FormFact?], minimum: CGFloat = 208) {
        self.items = items
        self.minimum = minimum
    }

    private var shown: [FormFact] { items.compactMap { $0 }.filter { $0.content != nil || $0.value?.nonEmpty != nil } }

    var body: some View {
        if !shown.isEmpty {
            FilledGrid(minimum: minimum) {
                ForEach(shown) { fact in
                    HStack(spacing: 12) {
                        if let icon = fact.icon?.nonEmpty { FormMark(icon, hue: fact.hue ?? blockHue ?? .sky) }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(fact.label).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                            Group {
                                if let content = fact.content { content } else { Text(fact.value ?? "") }
                            }
                            .font(Theme.text(15.2, weight: .bold)).foregroundStyle(Theme.inkStrong)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

// MARK: - Notices

/// Something to know (`info`), to check (`warn`), wrong or unsafe (`danger`), or done (`good`)
/// (web `FormNotice`): the tone washed at 14% behind the words, its icon in the tone's 60% mix.
/// Inside a sheet's body; a page's notices stay `NoticeCard`. Under the words it can hold its
/// own content (a list, a link button): `FormNotice(tone:title:) { content } action: { … }` (an
/// empty `action: {}` for none).
struct FormNotice<Content: View, Action: View>: View {
    enum Tone {
        case info, warn, danger, good

        /// The same tone as a `NoticeCard`'s.
        init(_ tone: NoticeCard.Tone) {
            switch tone {
            case .info, .custom: self = .info
            case .warning: self = .warn
            case .problem: self = .danger
            case .success, .lime: self = .good
            }
        }

        var color: Color {
            switch self {
            case .info: Hue.sky.color
            case .warn: Theme.mango
            case .danger: Theme.destructive
            case .good: Hue.mint.color
            }
        }

        var icon: String {
            switch self {
            case .info: "info"
            case .warn, .danger: "triangle-alert"
            case .good: "circle-check"
            }
        }
    }

    var tone: Tone = .info
    var title: String? = nil
    var message: String? = nil
    var icon: String? = nil
    let content: Content
    let action: Action

    init(tone: Tone = .info, title: String? = nil, message: String? = nil, icon: String? = nil,
         @ViewBuilder content: () -> Content, @ViewBuilder action: () -> Action) {
        self.tone = tone
        self.title = title
        self.message = message
        self.icon = icon
        self.content = content()
        self.action = action()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Glyph(icon?.nonEmpty ?? tone.icon, size: 20)
                .foregroundStyle(Theme.mix(tone.color, 60, with: Theme.inkStrong))
            VStack(alignment: .leading, spacing: 2) {
                if let title = title?.nonEmpty { Text(title).font(Theme.text(14, weight: .bold)) }
                if let message = message?.nonEmpty { Text(message).font(Theme.text(14)) }
                if Content.self != EmptyView.self {
                    VStack(alignment: .leading, spacing: 8) { content }
                        .font(Theme.text(14))
                        .padding(.top, title?.nonEmpty != nil || message?.nonEmpty != nil ? 6 : 0)
                }
            }
            .foregroundStyle(Theme.inkStrong)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            action
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone == .danger ? AnyShapeStyle(Theme.coralWash) : AnyShapeStyle(Theme.wash(tone.color, 14)), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .overlay {
            if tone == .danger { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.destructive.opacity(0.55), lineWidth: Theme.borderWidth) }
        }
        // Words only read as one; a notice with its own buttons keeps them reachable.
        .accessibilityElement(children: Content.self == EmptyView.self ? .combine : .contain)
    }
}

extension FormNotice where Content == EmptyView {
    init(tone: Tone = .info, title: String? = nil, message: String? = nil, icon: String? = nil, @ViewBuilder action: () -> Action) {
        self.init(tone: tone, title: title, message: message, icon: icon, content: { EmptyView() }, action: action)
    }
}

extension FormNotice where Content == EmptyView, Action == EmptyView {
    init(tone: Tone = .info, title: String? = nil, message: String? = nil, icon: String? = nil) {
        self.init(tone: tone, title: title, message: message, icon: icon, content: { EmptyView() }, action: { EmptyView() })
    }
}

// MARK: - Pets

/// A pet to choose, as a portrait (web `PetTile`): the big face (ringed in PAW Blue once chosen,
/// the tick on its corner), the name in Fredoka, "Dog · Beagle", and a note (red when it says why
/// it can't be chosen). On a `PetTile.grid` (at least 144 pt a tile).
struct PetTile: View {
    let name: String
    var species: String? = nil
    var photoURL: String? = nil
    let detail: String
    var note: String? = nil
    /// The note says why it can't be chosen.
    var alarm: Bool = false
    let selected: Bool
    var multiple: Bool = false
    var disabled: Bool = false
    let action: () -> Void

    init(name: String, species: String? = nil, photoURL: String? = nil, detail: String, note: String? = nil, alarm: Bool = false,
         selected: Bool, multiple: Bool = false, disabled: Bool = false, action: @escaping () -> Void) {
        self.name = name
        self.species = species
        self.photoURL = photoURL
        self.detail = detail
        self.note = note
        self.alarm = alarm
        self.selected = selected
        self.multiple = multiple
        self.disabled = disabled
        self.action = action
    }

    /// A pet from the client picker, with the line its sheet puts under it.
    init(pet: PickedPet, chosen: Bool, several: Bool, note: (text: String, disabled: Bool)?, action: @escaping () -> Void) {
        self.init(name: pet.name, species: pet.petSpecies, photoURL: pet.photoUrl,
                  detail: [PickerSpecies.label(pet.petSpecies), pet.petBreed?.nonEmpty].compactMap { $0 }.joined(separator: " · ").nonEmpty ?? L("Pet profile"),
                  note: note?.text, alarm: note?.disabled == true, selected: chosen, multiple: several,
                  disabled: note?.disabled == true && !chosen, action: action)
    }

    /// The pets' grid (web `.form-pets`): as many columns of at least 144 as fit, filling the row.
    static let grid = FilledGrid(minimum: 144)

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                PetAvatar(name: name, species: species, photoURL: photoURL, size: 72)
                    .overlay(Circle().strokeBorder(selected ? Theme.blue : .clear, lineWidth: 3))
                    .overlay(alignment: .bottomTrailing) {
                        if selected || multiple { ChoiceTick(on: selected).offset(x: 4, y: 4) }
                    }
                VStack(spacing: 2) {
                    Text(name).font(.brandHeading(16, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    Text(detail).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                    if let note = note?.nonEmpty {
                        Text(note).font(Theme.text(12, weight: .semibold)).foregroundStyle(alarm ? Theme.destructive : Theme.inkSoft)
                    }
                }
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(disabled ? AnyShapeStyle(Theme.surfaceMuted) : selected ? AnyShapeStyle(Theme.wash(Hue.sky.color, 12)) : AnyShapeStyle(Theme.surface), in: shape)
            .overlay(shape.strokeBorder(selected ? Theme.blue : Theme.borderSoft, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: disabled ? [5, 4] : [])))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
