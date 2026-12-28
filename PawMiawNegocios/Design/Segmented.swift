//
//  Segmented.swift
//  PawMiawNegocios
//
//  The web's pill controls: the segmented switch (a view: Día/Semana/Lista,
//  chosen = PAW Blue; page tabs: Clientes/Pacientes, chosen = raised white),
//  the day stepper (‹ Hoy ›) and a pill that opens a picker (a date, a person).
//  Never a system segmented Picker on a business screen.
//

import SwiftUI

struct Segmented<Value: Hashable>: View {
    enum Look {
        /// A view switch (provider.schedule.tsx): a 42 pt track, the chosen option in PAW Blue.
        case solid
        /// Page tabs and switches beside a 40 pt search (provider.clients.tsx, record-bits
        /// `Segmented`, catalog-bits `CatalogSegmented`): a 40 pt track, the chosen option raised
        /// in white, or in PAW Blue when the options wear a tone.
        case raised
    }

    struct Option {
        let value: Value
        let title: String
        var icon: String? = nil
        /// A quiet count after the title (web `CatalogSegmented` count; hidden on a phone).
        var count: Int? = nil
        /// A count bubble that stays on a phone (web record-bits `badge`): red when `attention`,
        /// a mango wash when it only waits.
        var badge: Int? = nil
        var attention: Bool = false
        /// The option wears its own colour (web `tonedTabClass`): its icon on a tinted chip,
        /// PAW Blue under white ink while chosen.
        var tone: ChipTone? = nil
    }

    let options: [Option]
    @Binding var selection: Value
    var look: Look = .solid
    var label: String = ""
    /// Phones: the options share the full width and drop their plain icons (web `fill`).
    var fill: Bool = false

    @Environment(\.horizontalSizeClass) private var sizeClass
    private var wide: Bool { sizeClass == .regular }
    private var stretches: Bool { fill && !wide }

    var body: some View {
        HStack(spacing: look == .solid ? 4 : 0) {
            ForEach(options, id: \.value) { option in
                Button {
                    withAnimation(.easeOut(duration: 0.15)) { selection = option.value }
                } label: {
                    SegmentLabel(option: option, chosen: option.value == selection, look: look, wide: wide, stretches: stretches)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.title.isEmpty ? (option.icon ?? "") : option.title)
                .accessibilityAddTraits(option.value == selection ? .isSelected : [])
            }
        }
        .padding(4)
        .frame(maxWidth: stretches ? .infinity : nil)
        .chipSurface(Theme.surfaceMuted, edge: Theme.borderSoft)
        .fixedSize(horizontal: !stretches, vertical: true)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}

private struct SegmentLabel<Value: Hashable>: View {
    let option: Segmented<Value>.Option
    let chosen: Bool
    let look: Segmented<Value>.Look
    let wide: Bool
    let stretches: Bool

    private var solid: Bool { look == .solid }

    private var ink: Color {
        guard chosen else { return Theme.inkSoft }
        return solid || option.tone != nil ? Theme.onBlue : Theme.inkStrong
    }

    private var fill: AnyShapeStyle {
        // Chosen is PAW Blue on every switch; the tone stays in the icon of the options that aren't.
        return solid || option.tone != nil ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.surface)
    }

    var body: some View {
        HStack(spacing: 6) {
            if let icon = option.icon {
                if let tone = option.tone {
                    ToneIcon(icon: icon, tone: tone, selected: chosen, selectedInk: Theme.onBlue)
                } else if !stretches {
                    Glyph(icon, size: 16)
                }
            }
            if !option.title.isEmpty { Text(option.title).lineLimit(1).minimumScaleFactor(stretches ? 0.8 : 1) }
            if wide, let count = option.count {
                Text("\(count)")
                    .font(.brandText(11.2, weight: .heavy))
                    .monospacedDigit()
                    .padding(.horizontal, 6)
                    .foregroundStyle(chosen && option.tone != nil ? Theme.onBlue : Theme.inkStrong)
                    .chipSurface(countFill)
            }
            if let badge = option.badge, badge > 0 {
                Text(badge > 99 ? "99+" : "\(badge)")
                    .font(.brandText(10.9, weight: .heavy))
                    .monospacedDigit()
                    .foregroundStyle(option.attention ? Color.white : Theme.inkStrong)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .chipSurface(option.attention ? AnyShapeStyle(Theme.destructive) : AnyShapeStyle(Theme.wash(Theme.mango, 40)))
            }
        }
        .font(.brandText(14, weight: .bold))
        .padding(.leading, option.tone != nil && option.icon != nil ? 6 : gutter)
        .padding(.trailing, gutter)
        .frame(maxWidth: stretches ? .infinity : nil)
        .frame(minHeight: 32)
        .foregroundStyle(ink)
        .background {
            if chosen {
                Capsule().fill(fill)
                    .shadow(color: Theme.navy.opacity(0.1), radius: 1.5, y: 1)
            }
        }
        .contentShape(Capsule())
    }

    /// 14 in a view switch, 16 in page tabs, 10 when the options share a phone's width.
    private var gutter: CGFloat { stretches ? 10 : (solid ? 14 : 16) }

    private var countFill: AnyShapeStyle {
        if chosen { return option.tone != nil ? AnyShapeStyle(Theme.onBlue.opacity(0.2)) : AnyShapeStyle(Theme.wash(Theme.blue, 14)) }
        return AnyShapeStyle(Theme.inkSoft.opacity(0.12))
    }
}

extension Segmented.Option {
    init(_ value: Value, _ title: String, icon: String? = nil, count: Int? = nil, badge: Int? = nil, attention: Bool = false, tone: ChipTone? = nil) {
        self.value = value
        self.title = title
        self.icon = icon
        self.count = count
        self.badge = badge
        self.attention = attention
        self.tone = tone
    }
}

/// A page's tab bar (web: the tab bars of Estancias, Hospital, Estética, Paseos, Domicilio —
/// `.solid` — and of the Store, Pharmacy, Finance — `.toned`, store-tabs.tsx / `PharmacyTabs`):
/// a white capsule with a 2 pt edge hugging its tabs. `.solid`: the open tab PAW Blue under its
/// ink, a pink count bubble. `.toned`: each tab's icon on a 28 chip of its tone, the open one
/// PAW Blue too under white, the count bubble swapping colours. On a phone
/// the tabs that aren't open show only their icon (and count).
struct ToneTabs<Value: Hashable>: View {
    enum Look { case solid, toned }

    struct Tab {
        let value: Value
        let title: String
        let icon: String
        var tone: ChipTone = .page
        var count: Int? = nil
    }

    let tabs: [Tab]
    @Binding var selection: Value
    var look: Look = .toned
    /// `.solid` tabs: 40 (Estética, Paseos, Hospital, Estancias) or 44 (Domicilio, read on the street).
    var height: CGFloat = 40
    var label: String = ""

    var body: some View {
        ScrollViewReader { scroll in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: look == .toned ? 2 : 0) {
                ForEach(tabs, id: \.value) { tab in
                    let chosen = tab.value == selection
                    Button {
                        withAnimation(.easeOut(duration: 0.15)) { selection = tab.value }
                    } label: {
                        Group {
                            if look == .toned { toned(tab, chosen: chosen) } else { solid(tab, chosen: chosen) }
                        }
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.count.map { $0 > 0 ? LF("%@, %d waiting", tab.title, $0) : tab.title } ?? tab.title)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                    .id(tab.value)
                }
            }
            .padding(4)
            .chipSurface(Theme.surface, edge: Theme.borderSoft)
            .padding(1)
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .fixedSize(horizontal: false, vertical: true)
        .mask(
            HStack(spacing: 0) {
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
            }
        )
        // Every tab says its name; the bar slides, and the chosen one is always in view.
        .onAppear { scroll.scrollTo(selection, anchor: .center) }
        .onChange(of: selection) { _, value in withAnimation(.easeOut(duration: 0.2)) { scroll.scrollTo(value, anchor: .center) } }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }

    private func toned(_ tab: Tab, chosen: Bool) -> some View {
        HStack(spacing: 8) {
            ToneIcon(icon: tab.icon, tone: tab.tone, selected: chosen, size: 28, glyph: 16, selectedInk: Theme.onBlue)
            Text(tab.title).lineLimit(1)
            if let count = tab.count, count > 0 { ToneCount(count: count, tone: tab.tone, selected: chosen) }
        }
        .font(.brandText(14, weight: .bold))
        .foregroundStyle(chosen ? Theme.onBlue : Theme.inkSoft)
        .padding(.leading, 10)
        .padding(.trailing, 16)
        .frame(minWidth: 44, minHeight: 44)
        .background {
            if chosen { Capsule().fill(Theme.blue).shadow(color: Theme.navy.opacity(0.1), radius: 1.5, y: 1) }
        }
    }

    private func solid(_ tab: Tab, chosen: Bool) -> some View {
        HStack(spacing: 8) {
            Glyph(tab.icon, size: 16)
            Text(tab.title).lineLimit(1)
            if let count = tab.count, count > 0 {
                Text("\(count)")
                    .font(.brandText(12, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(Theme.inkOnBright)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .chipSurface(Theme.pink)
            }
        }
        .font(.brandText(14, weight: .bold))
        .foregroundStyle(chosen ? Theme.onBlue : Theme.inkSoft)
        .padding(.horizontal, 16)
        .frame(minHeight: height)
        .background {
            if chosen { Capsule().fill(Theme.blue).shadow(color: Theme.navy.opacity(0.1), radius: 1.5, y: 1) }
        }
    }
}

extension ToneTabs.Tab {
    init(_ value: Value, _ title: String, icon: String, tone: ChipTone = .page, count: Int? = nil) {
        self.value = value
        self.title = title
        self.icon = icon
        self.tone = tone
        self.count = count
    }
}

/// A pill that shows a value and opens a picker: a date, a person, a sort
/// (web: the rounded-full select and date triggers). Use as a `Menu` label,
/// or put a `DatePicker` over it with `PillDatePicker`.
struct PillField: View {
    let text: String
    var icon: String? = "chevron-down"
    var leadingIcon: String? = nil
    var placeholder: Bool = false
    var height: CGFloat = 40

    var body: some View {
        HStack(spacing: 8) {
            if let leadingIcon { Glyph(leadingIcon, size: 16).foregroundStyle(Theme.inkSoft) }
            Text(text)
                .font(.brandText(15, weight: .semibold))
                .foregroundStyle(placeholder ? Theme.inkSoft : Theme.inkStrong)
                .lineLimit(1)
            Spacer(minLength: 8)
            if let icon { Glyph(icon, size: 16).foregroundStyle(Theme.inkSoft) }
        }
        .padding(.horizontal, 16)
        .frame(height: height)
        .background(Theme.surface, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
        .fixedSize(horizontal: true, vertical: false)
    }
}

/// A day chosen from a pill: the pill shows the day, the system calendar
/// opens over it (the date picker itself is invisible).
struct PillDatePicker: View {
    let text: String
    @Binding var date: Date
    var zone: TimeZone? = nil

    var body: some View {
        PillField(text: text, icon: "calendar")
            .opensCalendar { DatePicker("", selection: $date, displayedComponents: .date) } zone: { zone ?? Workspace.shared.timeZone }
    }
}

extension View {
    /// Lays a pill over a system date picker that opens from anywhere on it — and only on it. The
    /// picker is stretched to the pill's own size, measured: `clipShape` hides what a fixed
    /// stretch leaves outside, but that still took the taps of whatever was beside it.
    func opensCalendar<Picker: View>(@ViewBuilder _ picker: @escaping () -> Picker, zone: @escaping () -> TimeZone) -> some View {
        modifier(CalendarUnder(picker: picker, zone: zone))
    }
}

private struct CalendarUnder<Picker: View>: ViewModifier {
    let picker: () -> Picker
    let zone: () -> TimeZone
    @State private var pill = CGSize.zero
    @State private var natural = CGSize.zero

    private var stretch: CGSize {
        guard natural.width > 0, natural.height > 0, pill.width > 0 else { return CGSize(width: 1, height: 1) }
        return CGSize(width: pill.width / natural.width, height: pill.height / natural.height)
    }

    func body(content: Content) -> some View {
        content
            .fixedSize()
            .onGeometryChange(for: CGSize.self) { $0.size } action: { pill = $0 }
            .allowsHitTesting(false)
            .background {
                picker()
                    .labelsHidden()
                    .environment(\.timeZone, zone())
                    .fixedSize()
                    .onGeometryChange(for: CGSize.self) { $0.size } action: { natural = $0 }
                    .scaleEffect(stretch)
            }
            .clipShape(Capsule())
    }
}
