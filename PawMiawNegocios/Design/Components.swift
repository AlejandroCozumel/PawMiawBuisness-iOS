//
//  Components.swift
//  PawMiawNegocios
//
//  The shared pieces every business screen is built from. One component per
//  control, one look: a screen never draws its own card, chip or empty state.
//

import SwiftUI

// MARK: - Page

/// A page's scrolling column: the provider canvas, the full width on every device,
/// pull to refresh.
struct PageScroll<Content: View>: View {
    var spacing: CGFloat = 20
    var ground: Color = Theme.canvas
    var refresh: (() async -> Void)? = nil
    @ViewBuilder let content: () -> Content

    private enum Anchor { case top }

    var body: some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(alignment: .leading, spacing: spacing) { content() }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 16)
                    .id(Anchor.top)
            }
            .environment(\.pageToTop, PageToTop { withAnimation { scroller.scrollTo(Anchor.top, anchor: .top) } })
        }
        .scrollDismissesKeyboard(.interactively)
        .background(PageGround(color: ground))
        .refreshable { await refresh?() }
    }
}

// MARK: - Card

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    /// An attention card (web: "Por cobrar" coral, "Quedaron abiertas" mango): a wash of the tone and its border.
    var tint: Color? = nil
    var spacing: CGFloat = 12
    /// No shadow (a card inside a card, a sheet's box; web `rounded-card border` without `shadow-card`).
    var flat: Bool = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) { content() }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface(fill: tint.map { AnyShapeStyle(Theme.rowGround($0)) } ?? AnyShapeStyle(Theme.surface), accent: tint, elevated: !flat)
    }
}

extension View {
    /// Shared frame for padded cards and edge-to-edge sections. Boxes use the same frame at a smaller radius.
    func cardSurface(fill: AnyShapeStyle = AnyShapeStyle(Theme.surface), accent: Color? = nil, box: Bool = false, elevated: Bool = true, bordered: Bool = true) -> some View {
        modifier(CardSurface(fill: fill, accent: accent, box: box, elevated: elevated, bordered: bordered))
    }
}

private struct CardSurface: ViewModifier {
    let fill: AnyShapeStyle
    let accent: Color?
    let box: Bool
    let elevated: Bool
    let bordered: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: box ? Theme.boxRadius : Theme.cardRadius, style: .continuous)
        return content
            .containerShape(Rectangle())
            .background(fill, in: shape)
            .clipShape(shape)
            .overlay {
                if bordered {
                    shape.strokeBorder(accent ?? (elevated && !box ? Theme.cardOutline : Theme.borderSoft),
                                       lineWidth: Theme.borderWidth)
                        .allowsHitTesting(false)
                }
            }
            .modifier(CardElevation(elevated: elevated))
    }
}

private struct CardElevation: ViewModifier {
    let elevated: Bool
    func body(content: Content) -> some View {
        if elevated { content.cardShadow() } else { content }
    }
}

/// A titled group of a page: the title, an optional count or action, then its card(s).
struct PageSection<Content: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    if let subtitle { Text(subtitle).font(Theme.text(13)).foregroundStyle(Theme.inkSoft) }
                }
                Spacer(minLength: 8)
                trailing()
            }
            content()
        }
    }
}

extension PageSection where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.trailing = { EmptyView() }
        self.content = content
    }
}

/// A row inside a card: leading view, title + lines, trailing view, chevron when it opens something.
struct ListRow<Leading: View, Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    var detail: String? = nil
    var showsChevron: Bool = false
    @ViewBuilder var leading: () -> Leading
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            leading()
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.rowTitleFont).foregroundStyle(Theme.inkStrong).lineLimit(2)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(Theme.smallFont).foregroundStyle(Theme.inkSoft).lineLimit(2)
                }
                if let detail, !detail.isEmpty {
                    Text(detail).font(Theme.captionFont).foregroundStyle(Theme.inkSoft).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            trailing()
            if showsChevron {
                Glyph("chevron-right", size: 16).foregroundStyle(Theme.inkSoft)
            }
        }
        .padding(.vertical, 6)
        .contentShape(Rectangle())
    }
}

extension ListRow where Leading == EmptyView, Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, detail: String? = nil, showsChevron: Bool = false) {
        self.init(title: title, subtitle: subtitle, detail: detail, showsChevron: showsChevron, leading: { EmptyView() }, trailing: { EmptyView() })
    }
}

/// The rule between a sheet's parts and inside a card (a choice's footer, a tinted head's foot): a
/// solid hairline. It was dashed, as on the web; dots inside a card read as a broken second edge
/// (the owner, 15 Dec 2026), so dashes are kept only for empty places to fill (a photo, a signature).
struct StitchedDivider: View {
    var lineWidth: CGFloat = 1
    var color: Color = Theme.borderSoft

    var body: some View {
        Rectangle().fill(color).frame(height: min(lineWidth, 1))
    }
}

/// "Label: value" in a fact list.
struct FactRow: View {
    let label: String
    let value: String?
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(label).font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 8)
            Text(value?.nonEmpty ?? "—").font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Chips

/// A status (web `ProviderStatusChip`): uppercase, tracked, a 2 pt edge. One of the six
/// states (fill = edge = the state's colour, its ink), or a brand tone (lime, mango, aqua,
/// pink: the brand fill with a 2 pt PAW Blue edge and navy ink — a client "ARCHIVADO").
struct StatusChip: View {
    let text: String
    var state: ProviderState = .closed
    /// Drawn outlined and dashed: not a visit yet (a requested booking).
    var outlined: Bool = false
    /// A brand fill instead of a state (`tone="lime"` on the web).
    var brand: Color? = nil
    /// The small size of a row (9.9 pt, as a tag).
    var small: Bool = false

    init(text: String, state: ProviderState, outlined: Bool = false, small: Bool = false) {
        self.text = text
        self.state = state
        self.outlined = outlined
        self.small = small
    }

    init(text: String, brand: Color, small: Bool = false) {
        self.text = text
        self.brand = brand
        self.small = small
    }

    var body: some View {
        HStack(spacing: 6) {
            if brand == nil { ChipDot(state.color, size: small ? 6 : 8) }
            Text(text).lineLimit(1)
        }
        .font(.brandText(small ? 11.2 : 12.8, weight: .bold))
        .padding(.horizontal, small ? 8 : 12)
        .padding(.vertical, small ? 2 : 4)
        .foregroundStyle(brand != nil ? Theme.inkOnBright : Theme.inkStrong)
        .chipSurface(fill, edge: edge, dashed: outlined)
    }

    private var fill: AnyShapeStyle {
        if let brand { return AnyShapeStyle(brand) }
        return AnyShapeStyle(Theme.surface)
    }

    private var edge: Color {
        guard let brand else { return state.color }
        return brand == Theme.blue ? Theme.lime : Theme.blueFixed
    }
}

struct ChipDot: View {
    let color: Color
    var size: CGFloat

    init(_ color: Color, size: CGFloat = 8) {
        self.color = color
        self.size = size
    }

    var body: some View {
        Circle().fill(color).frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension View {
    func chipSurface(_ fill: some ShapeStyle, edge: Color? = nil, dashed: Bool = false) -> some View {
        chipSurface(fill, stroke: edge.map { AnyShapeStyle($0) }, dashed: dashed)
    }

    func chipSurface(_ fill: some ShapeStyle, stroke: AnyShapeStyle?, dashed: Bool = false) -> some View {
        background(fill, in: Capsule())
            .overlay {
                if let stroke {
                    Capsule()
                        .strokeBorder(stroke, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: dashed ? [4, 3] : []))
                        .allowsHitTesting(false)
                }
            }
    }

    /// Filters use a semantic outline at rest and a solid fill when selected.
    func filterChipSurface(selected: Bool, accent: Color? = nil, selectedFill: Color? = nil, onSelected: Color? = nil) -> some View {
        foregroundStyle(selected ? (onSelected ?? Theme.surface) : Theme.inkStrong)
            .chipSurface(selected ? (selectedFill ?? Theme.inkStrong) : Theme.surface,
                         edge: selected ? nil : (accent ?? Theme.borderStrong))
            .contentShape(Capsule())
    }
}

/// A category (a service, a room, a role): a hue, never a status colour. The icon is the
/// web's Lucide one (an SF name maps to it).
struct HueChip: View {
    let text: String
    var hue: Hue = .grey
    var systemImage: String? = nil

    var body: some View {
        HStack(spacing: 4) {
            if let systemImage { Glyph(systemImage, size: 12) }
            Text(text).lineLimit(1)
        }
        .font(.brandText(12, weight: .bold))
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .foregroundStyle(hue.ink)
        .chipSurface(Theme.rowGround(hue.color))
    }
}

/// The one small pill of a row, in any tone (web visit-row `Chip`, `HubChip`, agenda-list
/// `Pill`, inventory `TonePill`, record `StatusPill`/`RecordTypeChip`, hospital `PILL`,
/// grooming `StagePill`, `RxChip`, `StatusTag`, home-visit `StatePill`, `RoleChip`): a capsule,
/// the tone's wash, navy words. The fixed tones are §9.3's; `.custom` takes any colour at
/// `percent` (24 unless told). A 6 dot, an icon, a count, an outline, a dashed "pending"
/// edge, or the triage ring may join it. Sizes: `.small` 11.2 (a row's chip), `.medium` 12
/// at 24 tall (a tag beside a title), `.large` 12.8 at 28 (a state pill), `.wide` 14 at 28,
/// `.header` 14 at 36 (a state shown among a module header's actions: the Store's register).
struct Chip: View {
    enum Tone: Equatable {
        case muted, danger, warn, good, info, online
        /// Any colour (a status, a hue, a stage) washed at `percent`.
        case custom(Color)
    }
    enum Size { case small, medium, large, wide, header }

    let text: String
    var tone: Tone = .muted
    var icon: String? = nil
    /// Dashed and unfilled: waiting for an answer (a requested booking).
    var pending: Bool = false
    /// A 6 pt dot before the words.
    var dot: Color? = nil
    /// A number after the words.
    var count: Int? = nil
    /// The wash of a custom tone (100 = the solid colour).
    var percent: Double? = nil
    /// The words' ink (navy unless the tone says otherwise).
    var ink: Color? = nil
    /// The icon's ink and size when it wears the tone (a record's kind).
    var iconInk: AnyShapeStyle? = nil
    var iconSize: CGFloat? = nil
    var weight: Font.Weight = .bold
    /// An outline of the tone at this percent over the border colour.
    var border: Double? = nil
    /// No fill, a 1 pt grey outline (an email that is only a link).
    var outlined: Bool = false
    /// The triage badge: an outline in the tone, extrabold uppercase, tracked.
    var ring: Bool = false
    var size: Size = .small
    /// Faint words after the text (a source's day and page). They stay whole; the text truncates first.
    var detail: String? = nil
    /// How many lines the words may take: one, or three when they list what is missing.
    private var lines = 1
    @Environment(\.onModuleHero) private var onModuleHero

    init(text: String, tone: Tone = .muted, icon: String? = nil, pending: Bool = false, dot: Color? = nil, count: Int? = nil, percent: Double? = nil, ink: Color? = nil, iconInk: AnyShapeStyle? = nil, iconSize: CGFloat? = nil, weight: Font.Weight = .bold, border: Double? = nil, outlined: Bool = false, ring: Bool = false, size: Size = .small, detail: String? = nil) {
        self.text = text
        self.tone = tone
        self.icon = icon
        self.pending = pending
        self.dot = dot
        self.count = count
        self.percent = percent
        self.ink = ink
        self.iconInk = iconInk
        self.iconSize = iconSize
        self.weight = weight
        self.border = border
        self.outlined = outlined
        self.ring = ring
        self.size = size
        self.detail = detail
    }

    /// Something that has to be there and isn't ("No price", "No bill yet", "No address yet"): red, with the
    /// alert mark, the same on every screen. What is optional stays grey, what waits for someone stays mango.
    static func missing(_ text: String, size: Size = .small) -> Chip {
        var chip = Chip(text: text, tone: .danger, icon: "circle-alert", size: size)
        chip.lines = 3
        return chip
    }

    /// A chip of a status or hue colour (`.custom(color)`).
    init(_ text: String, color: Color, percent: Double = 24, icon: String? = nil, dot: Bool = false, size: Size = .small) {
        self.init(text: text, tone: .custom(color), icon: icon, dot: dot ? color : nil, percent: percent, size: size)
    }

    private var fontSize: CGFloat {
        switch size {
        case .small: 11.2
        case .medium: 12
        case .large: 12.8
        case .wide, .header: 14
        }
    }

    var body: some View {
        HStack(spacing: size == .small ? 4 : size == .header ? 8 : 6) {
            if let dot { ChipDot(dot, size: size == .small ? 6 : 8) }
            if let icon {
                Glyph(icon, size: iconSize ?? (size == .small ? 12 : size == .header ? 16 : 14))
                    .modifier(ChipIconInk(color: iconInk))
            }
            Text(ring ? text.uppercased() : text).lineLimit(lines).multilineTextAlignment(.leading)
            if let detail {
                Text(detail)
                    .font(.brandText(fontSize, weight: .semibold))
                    .foregroundStyle(Theme.inkSoft)
                    .lineLimit(1)
                    .fixedSize()
                    .layoutPriority(1)
            }
            if let count { Text("\(count)").monospacedDigit() }
        }
        .font(.brandText(fontSize, weight: ring ? .heavy : weight))
        .tracking(ring ? fontSize * 0.08 : 0)
        .foregroundStyle(ink ?? defaultInk)
        .padding(.horizontal, size == .small ? 8 : size == .wide ? 12 : size == .header ? 14 : 10)
        .padding(.vertical, size == .small ? 2 : 0)
        .frame(minHeight: size == .medium ? 24 : size == .small ? nil : size == .header ? 36 : 28)
        .chipSurface(pending || outlined ? AnyShapeStyle(Color.clear) : fill, stroke: edge, dashed: pending)
    }

    private var edge: AnyShapeStyle? {
        if pending { return AnyShapeStyle(ProviderState.waiting.color) }
        if onModuleHero && size == .header { return AnyShapeStyle(Theme.heroOutline) }
        if outlined { return AnyShapeStyle(Theme.borderSoft) }
        if ring { return AnyShapeStyle(color) }
        // Red is the one tone with an edge of its own: it has to be seen among the others.
        return (border ?? (tone == .danger ? 55 : nil)).map { AnyShapeStyle(Theme.mix(color, $0, with: Theme.borderSoft)) }
    }

    /// The tone's own colour (its dot, edge and ring).
    private var color: Color {
        switch tone {
        case .muted: Theme.inkSoft
        case .danger: Theme.destructive
        case .warn: Theme.mango
        case .good: Theme.lime
        case .info: Theme.aqua
        case .online: Theme.lavender
        case .custom(let color): color
        }
    }

    private var fill: AnyShapeStyle {
        switch tone {
        case .muted: AnyShapeStyle(Theme.surfaceMuted)
        case .danger: AnyShapeStyle(Theme.coralWash)
        case .warn: AnyShapeStyle(Theme.wash(Theme.mango, 25))
        case .good: AnyShapeStyle(Theme.wash(Theme.lime, 30))
        case .info: AnyShapeStyle(Theme.wash(Theme.aqua, 22))
        case .online: AnyShapeStyle(Theme.wash(Theme.lavender, 30))
        case .custom(let color):
            (percent ?? 24) >= 100 ? AnyShapeStyle(color) : AnyShapeStyle(Theme.wash(color, percent ?? 24))
        }
    }

    private var defaultInk: Color {
        switch tone {
        case .muted: Theme.inkSoft
        case .danger: Theme.coralText
        case .custom: (percent ?? 24) >= 100 ? Theme.inkOnBright : Theme.inkStrong
        default: Theme.inkStrong
        }
    }
}

private struct ChipIconInk: ViewModifier {
    let color: AnyShapeStyle?
    func body(content: Content) -> some View {
        if let color { content.foregroundStyle(color) } else { content }
    }
}

/// An outlined tag on a row (web `ProviderClientLinkBadge`, `ClientStatusPill`): uppercase,
/// tracked. "SOLO EN LA CLÍNICA" is grey and empty, "FAMILIA VINCULADA" blue; with a `tone`
/// it is a status pill ("PROSPECTO" lavender, "ARCHIVADO" grey: the tone at 24% with a 70%
/// edge). Sizes: `.xs` 9.9 (a row), `.sm` 10.9, `.header` 12 at 32 tall (a sheet's context).
struct TagChip: View {
    enum Size { case xs, sm, header }
    let text: String
    var icon: String? = nil
    var linked: Bool = false
    /// A status pill's colour (lavender for a lead, the border colour for the rest).
    var tone: Color? = nil
    var size: Size = .xs

    var body: some View {
        HStack(spacing: tone == nil ? 6 : 4) {
            if let icon { Glyph(icon, size: size == .xs ? 12 : 14) }
            Text(text.uppercased()).lineLimit(1)
        }
        .font(.brandText(fontSize, weight: linked || tone != nil ? .bold : .semibold))
        .tracking(fontSize * 0.12)
        .foregroundStyle(tone != nil ? Theme.inkStrong : linked ? Theme.blueStrong : Theme.inkSoft)
        .padding(.horizontal, size == .xs ? 8 : size == .sm ? 10 : 12)
        .padding(.vertical, size == .xs ? 2 : size == .sm ? 4 : 0)
        .frame(minHeight: size == .header ? 32 : nil)
        .chipSurface(fill, stroke: edge)
    }

    private var fontSize: CGFloat {
        switch size {
        case .xs: 9.9
        case .sm: 10.9
        case .header: 12
        }
    }

    private var fill: AnyShapeStyle {
        if let tone { return AnyShapeStyle(Theme.wash(tone, 24)) }
        return linked ? AnyShapeStyle(Theme.wash(Theme.blue, 12)) : AnyShapeStyle(Color.clear)
    }

    private var edge: AnyShapeStyle {
        if let tone { return AnyShapeStyle(Theme.mix(tone, 70, with: Theme.borderSoft)) }
        return linked ? AnyShapeStyle(Theme.mix(Theme.blue, 55, with: Theme.borderSoft)) : AnyShapeStyle(Theme.borderSoft)
    }
}

/// A count badge (a sidebar number, a tab's waiting work).
struct CountBadge: View {
    let count: Int
    var color: Color = Theme.destructive
    /// The bell caps at "9+", the sidebar at "99+".
    var cap: Int = 99
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        if count > 0 {
            Text(count > cap ? "\(cap)+" : "\(count)")
                .font(.brandText(10.9, weight: .heavy))
                .foregroundStyle(scheme == .dark ? Theme.inkOnBright : .white)
                .padding(.horizontal, 6)
                .frame(minWidth: 20, minHeight: 20)
                .background(color, in: Capsule())
        }
    }
}

/// A filter in a row of filters (web `FilterChip`, the wash chip): 36 tall,
/// a shared outline, 14 bold. Off: white, grey border, grey text. On: the chip's
/// colour at 26% with a deeper border of it and navy text. A dot, an icon or a
/// face may lead; a count (12 extrabold, grey) may follow. `solid` is the
/// notification feed's filter (a 2 pt edge, solid PAW Blue when on). With `onRemove`
/// it is the chip of a choice made elsewhere ("Luna · Carmen ✕"), always on.
struct FilterChip: View {
    let title: String
    var count: Int? = nil
    let isSelected: Bool
    var tone: Color = Theme.blue
    var dot: Color? = nil
    var icon: String? = nil
    var solid: Bool = false
    var face: AnyView? = nil
    var onRemove: (() -> Void)? = nil
    var removeLabel: String = L("Remove")
    let action: () -> Void

    init(title: String, count: Int? = nil, isSelected: Bool, tone: Color = Theme.blue, dot: Color? = nil, icon: String? = nil, solid: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.count = count
        self.isSelected = isSelected
        self.tone = tone
        self.dot = dot
        self.icon = icon
        self.solid = solid
        self.action = action
    }

    /// The chip of a choice made elsewhere: a face, the words and a ✕ that undoes it.
    init(title: String, face: AnyView? = nil, removeLabel: String, onRemove: @escaping () -> Void) {
        self.title = title
        self.isSelected = true
        self.face = face
        self.removeLabel = removeLabel
        self.onRemove = onRemove
        self.action = {}
    }

    var body: some View {
        if let onRemove {
            HStack(spacing: 6) {
                if let face { face.frame(width: 28, height: 28).clipShape(Circle()) }
                Text(title).lineLimit(1)
                Button(action: onRemove) {
                    Glyph("x", size: 14).frame(width: 28, height: 28).contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(removeLabel)
            }
            .font(.brandText(14, weight: .bold))
            .foregroundStyle(Theme.inkStrong)
            .padding(.leading, face == nil ? 12 : 4)
            .padding(.trailing, 4)
            .frame(minHeight: 36)
            .chipSurface(Theme.rowGround(tone), edge: tone)
            .accessibilityElement(children: .contain)
        } else {
            let selectedInk = solid ? Theme.onBlue : Theme.surface
            Button(action: action) {
                HStack(spacing: 6) {
                    if let dot { ChipDot(isSelected ? selectedInk : dot) }
                    if let icon { Glyph(icon, size: 14) }
                    Text(title).lineLimit(1)
                    if let count { countView(count) }
                }
                .font(.brandText(14, weight: .bold))
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .filterChipSurface(selected: isSelected, accent: dot ?? (tone == Theme.blue ? nil : tone),
                                   selectedFill: solid ? Theme.blue : nil, onSelected: selectedInk)
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isSelected ? .isSelected : [])
        }
    }

    @ViewBuilder
    private func countView(_ count: Int) -> some View {
        if solid {
            Text("\(count)")
                .font(.brandText(12, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(isSelected ? Theme.onBlue : Theme.inkStrong)
                .padding(.horizontal, 6)
                .background(isSelected ? Theme.onBlue.opacity(0.2) : Theme.inkSoft.opacity(0.12), in: Capsule())
        } else if count > 0 {
            Text(count > 99 ? "99+" : "\(count)").font(.brandText(12, weight: .heavy)).monospacedDigit()
        }
    }

}

// MARK: - Toned chips (web catalog-bits.tsx, §5.3 B and C)

/// The icon of a toned tab or chip on its small round chip (web `TonedTabIcon`): quiet, the
/// tone's 24% wash with the deep shade (dark: the tone lightened); chosen, a white veil on
/// the fill. `dot` draws an 8 pt dot instead of an icon.
struct ToneIcon: View {
    let icon: String
    let tone: ChipTone
    let selected: Bool
    var size: CGFloat = 24
    var glyph: CGFloat = 14
    var dot: Bool = false
    /// The ink of the fill it sits on while chosen: white on a deep shade, `Theme.onBlue` on PAW Blue.
    var selectedInk: Color = .white
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if dot { Circle().frame(width: 8, height: 8) } else { Glyph(icon, size: glyph) }
        }
        .foregroundStyle(selected ? AnyShapeStyle(selectedInk) : quiet)
        .frame(width: size, height: size)
        .background(selected ? AnyShapeStyle(selectedInk.opacity(0.2)) : AnyShapeStyle(Theme.wash(tone.color, 24)), in: Circle())
    }

    private var quiet: AnyShapeStyle {
        scheme == .dark ? AnyShapeStyle(Theme.mix(tone.color, 70, with: Theme.inkStrong)) : AnyShapeStyle(tone.fill)
    }
}

/// The count on a toned chip or tab: white on the deep shade while quiet, the deep shade on
/// white while on (20 tall, 10.9 extrabold).
struct ToneCount: View {
    let count: Int
    let tone: ChipTone
    let selected: Bool

    var body: some View {
        Text(count > 99 ? "99+" : "\(count)")
            .font(.brandText(10.9, weight: .heavy))
            .monospacedDigit()
            .foregroundStyle(selected ? tone.fill : Color.white)
            .padding(.horizontal, 6)
            .frame(minWidth: 20, minHeight: 20)
            .background(selected ? Color.white : tone.fill, in: Capsule())
    }
}

/// A filter that is on or off in its own colour (web `CatalogFilterChip`, §5.3): 40 tall,
/// the shared outline, 14 bold. Toned (B): quiet it is white with only its icon chip tinted; on, the
/// tone's deep shade under white. Plain (C, `plain:`): on = the colour's edge, its 12% wash and
/// navy words, the count on the colour.
struct ToneChip: View {
    let title: String
    var icon: String? = nil
    var tone: ChipTone = .page
    var count: Int? = nil
    /// An 8 pt dot in the icon chip instead of an icon (the bills' status chips).
    var dot: Bool = false
    /// The plain chip's colour (C); nil = toned (B).
    var plain: Color? = nil
    /// The plain chip's leading dot (a payment method).
    var plainDot: Color? = nil
    /// The plain chip's count ink on a bright colour (mango, lime): navy instead of white.
    var countInk: Color = .white
    let isOn: Bool
    let action: () -> Void

    /// Toned (B).
    init(_ title: String, icon: String? = nil, tone: ChipTone = .page, count: Int? = nil, dot: Bool = false, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.icon = dot ? (icon ?? "circle") : icon
        self.tone = tone
        self.count = count
        self.dot = dot
        self.isOn = isOn
        self.action = action
    }

    /// Plain (C).
    init(_ title: String, icon: String? = nil, plain: Color, dot: Color? = nil, count: Int? = nil, countInk: Color = .white, isOn: Bool, action: @escaping () -> Void) {
        self.title = title
        self.icon = icon
        self.plain = plain
        self.plainDot = dot
        self.count = count
        self.countInk = countInk
        self.isOn = isOn
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Group {
                if let plain { plainBody(plain) } else { tonedBody }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private var tonedBody: some View {
        HStack(spacing: 6) {
            if let icon { ToneIcon(icon: icon, tone: tone, selected: isOn, dot: dot) }
            Text(title).lineLimit(1)
            if let count, count > 0 { ToneCount(count: count, tone: tone, selected: isOn) }
        }
        .font(.brandText(14, weight: .bold))
        .padding(.leading, icon == nil ? 14 : 8)
        .padding(.trailing, 14)
        .frame(minHeight: 40)
        .filterChipSurface(selected: isOn, accent: tone.color, selectedFill: tone.fill, onSelected: .white)
    }

    private func plainBody(_ color: Color) -> some View {
        HStack(spacing: 6) {
            if let plainDot { ChipDot(isOn ? Theme.surface : plainDot) }
            if let icon { Glyph(icon, size: 16) }
            Text(title).lineLimit(1)
            if let count, count > 0 {
                Text("\(count)").font(.brandText(10.9, weight: .heavy)).monospacedDigit()
                    .foregroundStyle(countInk)
                    .padding(.horizontal, 6)
                    .frame(minWidth: 20, minHeight: 20)
                    .background(color, in: Capsule())
            }
        }
        .font(.brandText(14, weight: .bold))
        .padding(.horizontal, 14)
        .frame(minHeight: 40)
        .filterChipSurface(selected: isOn, accent: color)
    }
}

/// A menu that filters, drawn as a toned chip (web `CatalogMenuChip`): a `Menu`'s label.
struct ToneMenuLabel: View {
    let title: String
    var icon: String? = nil
    var tone: ChipTone = .page
    var isOn: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            if let icon { ToneIcon(icon: icon, tone: tone, selected: isOn) }
            Text(title).lineLimit(1)
            Glyph("chevron-down", size: 14).opacity(0.8)
        }
        .font(.brandText(14, weight: .bold))
        .padding(.leading, icon == nil ? 14 : 8)
        .padding(.trailing, 12)
        .frame(minHeight: 40)
        .filterChipSurface(selected: isOn, accent: tone.color, selectedFill: tone.fill, onSelected: .white)
    }
}

/// The 1 × 24 rule between a chip row's groups (web: before a select in a chip row).
struct ChipRule: View {
    var body: some View { Rectangle().fill(Theme.borderSoft).frame(width: 1, height: 24).padding(.horizontal, 4) }
}

/// A filter that opens a menu (a person, a room, a location, a sort): a 36 pt
/// bold capsule with a chevron, used as a `Menu`'s label.
struct FilterMenuLabel: View {
    let title: String
    var selected: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            Text(title).lineLimit(1)
            Glyph("chevron-down", size: 16).foregroundStyle(Theme.inkSoft)
        }
        .font(.brandText(14, weight: .bold))
        .foregroundStyle(Theme.inkStrong)
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .frame(height: 36)
        .chipSurface(selected ? AnyShapeStyle(Theme.rowGround(Theme.blue)) : AnyShapeStyle(Theme.surface),
                     edge: selected ? Theme.blue : Theme.borderStrong)
    }
}

/// The status tabs of a board (web: "Todo 0 · En espera 0 …"): 34 tall, 13
/// bold, each edged in the colour of what it holds; the chosen one filled
/// with its deep shade (navy, white in dark, for "Todo").
struct StatusTabs<Value: Hashable>: View {
    let options: [(value: Value, title: String, count: Int?)]
    @Binding var selection: Value
    /// The colour of what a tab holds: its dot, its edge and, chosen, its fill.
    var tones: [Value: ChipTone] = [:]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.value) { option in
                    let chosen = option.value == selection
                    let tone = tones[option.value]
                    Button { selection = option.value } label: {
                        HStack(spacing: 6) {
                            if let tone { ChipDot(chosen ? .white : tone.color) }
                            Text(option.title)
                            if let count = option.count {
                                Text("\(count)").monospacedDigit()
                            }
                        }
                        .font(.brandText(13, weight: .bold))
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .filterChipSurface(selected: chosen, accent: tone?.color, selectedFill: tone?.fill,
                                           onSelected: tone == nil ? nil : .white)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }
}

/// A horizontal, scrolling row of filter chips over a value.
struct FilterBar<Value: Hashable>: View {
    let options: [(value: Value, title: String, count: Int?)]
    @Binding var selection: Value

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(options, id: \.value) { option in
                    FilterChip(title: option.title, count: option.count, isSelected: selection == option.value) { selection = option.value }
                }
            }
            .padding(.vertical, 2)
        }
    }
}

// MARK: - States

struct LoadingState: View {
    var text: String? = nil
    var body: some View {
        VStack(spacing: 12) {
            ProgressView().controlSize(.large).tint(Theme.blue)
            if let text { Text(text).font(Theme.smallFont).foregroundStyle(Theme.inkSoft) }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }
}

/// "Ver historial de Luna": a pet's whole history (the patient chart, only to read), where a
/// visit or a stay is open. Only for whoever can open the chart; a list row's way in stays the pet's
/// photo and name. (docs/patient-chart.md in PawMiawIos)
struct PetHistoryButton: View {
    let petName: String
    var clientId: String? = nil
    let petId: String?
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass

    static func shows(petId: String?, in workspace: Workspace) -> Bool {
        petId?.nonEmpty != nil && workspace.can(.clientsView)
    }

    var body: some View {
        if let petId, Self.shows(petId: petId, in: workspace) {
            RouteLink(ProviderRoute.petHistory(clientId: clientId, petId: petId)) {
                PMButtonContent(title: LF("See %@’s history", petName), icon: "file-text", variant: .outline)
                    .lineLimit(1)
            }
            .buttonStyle(.pm(.outline, fullWidth: sizeClass != .regular))
        }
    }
}

/// The one empty state (web `ProviderEmptyState`): a round tinted well with
/// the icon, a heading, a line of help and the actions. `panel` is a dashed
/// card for a page or section that is all empty; `inline` sits inside a card.
struct EmptyState<Actions: View>: View {
    var systemImage: String = "tray"
    let title: String
    var message: String? = nil
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil
    var accent: Color = Theme.aqua
    var panel: Bool = false
    @ViewBuilder var extraActions: () -> Actions

    init(systemImage: String = "tray", title: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil, accent: Color = Theme.aqua, panel: Bool = false, @ViewBuilder extraActions: @escaping () -> Actions) {
        self.systemImage = systemImage
        self.title = title
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
        self.accent = accent
        self.panel = panel
        self.extraActions = extraActions
    }

    var body: some View {
        VStack(spacing: 0) {
            IconBadge(icon: systemImage, accent: accent, size: 56, iconSize: 28, ink: .strong, washPercent: 22)
            Text(title.hasSuffix(".") && !title.hasSuffix("..") ? String(title.dropLast()) : title)
                .font(.brandHeading(20, relativeTo: .title3))
                .foregroundStyle(Theme.inkStrong)
                .multilineTextAlignment(.center)
                .padding(.top, 12)
            if let message = message?.nonEmpty {
                Text(message).font(.brandText(14)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                    .frame(maxWidth: 512)
                    .padding(.top, 4)
            }
            if (actionTitle != nil && action != nil) || Actions.self != EmptyView.self {
                FlowLayout(spacing: 10, lineSpacing: 10, centered: true) {
                    if let actionTitle, let action {
                        PMButton(actionTitle, size: .header, action: action)
                    }
                    extraActions()
                }
                .padding(.top, 16)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, panel ? 36 : 28)
        .frame(maxWidth: .infinity)
        .background {
            if panel {
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).fill(Theme.surface)
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(Theme.borderSoft, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [6, 5]))
            }
        }
    }
}

extension EmptyState where Actions == EmptyView {
    init(systemImage: String = "tray", title: String, message: String? = nil, actionTitle: String? = nil, action: (() -> Void)? = nil, accent: Color = Theme.aqua, panel: Bool = false) {
        self.init(systemImage: systemImage, title: title, message: message, actionTitle: actionTitle, action: action, accent: accent, panel: panel, extraActions: { EmptyView() })
    }
}

/// The shared recovery card for a failed load. Screens give it their retry so it can
/// show the working state while the request runs.
struct ErrorState: View {
    let message: String
    var title: String? = nil
    var retry: (() async -> Void)? = nil
    @State private var retrying = false

    var body: some View {
        // Screen models carry localized error text, sometimes with extra context.
        let offlineMessage = APIError.offline().message
        let offline = message.contains(offlineMessage)
        let details = offline
            ? message.replacingOccurrences(of: offlineMessage, with: L("Check your Wi-Fi or mobile data, then try again."))
            : message
        NoticeCard(
            tone: .problem,
            title: offline ? L("You’re offline") : title ?? L("Couldn’t load this"),
            message: details,
            icon: offline ? "wifi-off" : "triangle-alert",
            look: .banner,
            actionTitle: retry == nil ? nil : L("Try again"),
            actionIcon: "refresh-cw",
            isWorking: retrying,
            action: retry.map { work in { runRetry(work) } }
        )
    }

    private func runRetry(_ work: @escaping () async -> Void) {
        guard !retrying else { return }
        retrying = true
        Task {
            defer { retrying = false }
            await work()
        }
    }
}

/// What a person sees where their role can't open something.
struct NoAccessState: View {
    var message: String = L("Your role can't see this. Ask the owner of the business.")
    var body: some View {
        EmptyState(systemImage: "lock.fill", title: L("Not for your role"), message: message)
    }
}

/// A notice (web `Notice` of inventory-bits / pharmacy, `RxNotice`, Home's page banners,
/// the hospital page's notice). Three looks:
/// - `.inline` (§3.5): 16 corners, an outline of the state at 55%, its wash at 10%, 14 type.
///   With a title the icon sits on the title's line and the message runs below; without one
///   the icon leads the message (or the custom content).
/// - `.banner` (§3.5 page banner, the clock check, families' requests, a legal note): a 1 pt
///   edge at 45%, the wash at 14%, 16/12 padding, the title's sentence bold and the message
///   after it, and one primary action.
/// - `.page` (the hospital page's notice): a card-round band, the wash at 10% with a 2 pt edge at
///   45%, a 40 white disc with the icon, the title bold with its byline, the content under it.
/// `icon`: "" = the tone's own, nil = none.
struct NoticeCard: View {
    enum Tone: Equatable {
        case info, warning, problem, success
        /// A prescription's "all good": MIAW yellow.
        case lime
        case custom(Color)
    }
    enum Look { case inline, banner, page }

    let tone: Tone
    var title: String? = nil
    var count: Int? = nil
    var message: String? = nil
    var icon: String? = ""
    var look: Look = .inline
    /// Who did it, after the title (`.page`).
    var byline: String? = nil
    var actionTitle: String? = nil
    private var explicitActionVariant: ButtonVariant? = nil
    var actionIcon: String? = nil
    var isWorking: Bool = false
    var action: (() -> Void)? = nil
    var onDismiss: (() -> Void)? = nil
    var dismissLabel: String? = nil
    var content: AnyView? = nil
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(tone: Tone, title: String? = nil, count: Int? = nil, message: String? = nil, icon: String? = "", look: Look = .inline, byline: String? = nil, actionTitle: String? = nil, actionVariant: ButtonVariant? = nil, actionIcon: String? = nil, isWorking: Bool = false, onDismiss: (() -> Void)? = nil, dismissLabel: String? = nil, action: (() -> Void)? = nil) {
        self.tone = tone
        self.title = title
        self.count = count
        self.message = message
        self.icon = icon
        self.look = look
        self.byline = byline
        self.actionTitle = actionTitle
        self.explicitActionVariant = actionVariant
        self.actionIcon = actionIcon
        self.isWorking = isWorking
        self.onDismiss = onDismiss
        self.dismissLabel = dismissLabel
        self.action = action
    }

    /// A notice with its own content (a list, a button row) under or beside the title.
    init<Content: View>(tone: Tone, title: String? = nil, count: Int? = nil, icon: String? = "", look: Look = .inline, byline: String? = nil, onDismiss: (() -> Void)? = nil, dismissLabel: String? = nil, @ViewBuilder content: () -> Content) {
        self.tone = tone
        self.title = title
        self.count = count
        self.icon = icon
        self.look = look
        self.byline = byline
        self.onDismiss = onDismiss
        self.dismissLabel = dismissLabel
        self.content = AnyView(content())
    }

    private var color: Color {
        switch tone {
        case .info: ProviderState.upcoming.color
        case .warning: ProviderState.waiting.color
        case .problem: ProviderState.problem.color
        case .success: ProviderState.done.color
        case .lime: Theme.lime
        case .custom(let color): color
        }
    }

    private var glyph: String? {
        guard let icon else { return nil }
        if !icon.isEmpty { return icon }
        switch tone {
        case .info, .custom: return "info"
        case .warning: return "circle-alert"
        case .problem: return "triangle-alert"
        case .success, .lime: return "circle-check"
        }
    }

    private var iconInk: Color {
        if case .problem = tone, look == .inline { return Theme.destructive }
        return Theme.inkStrong
    }

    var body: some View {
        switch look {
        case .inline: inline
        case .banner: banner
        case .page: page
        }
    }

    private var box: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    @ViewBuilder
    private var actionButton: some View {
        if let actionTitle, let action {
            PMButton(actionTitle, trailingIcon: actionIcon?.nonEmpty, variant: explicitActionVariant ?? .outline, size: .compact, isWorking: isWorking, action: action)
        }
    }

    private var inline: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title = title?.nonEmpty {
                HStack(alignment: .top, spacing: 10) {
                    if let glyph { Glyph(glyph, size: 16).foregroundStyle(iconInk).padding(.top, 2) }
                    Text(title).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
                }
                if let message = message?.nonEmpty { Text(message).font(Theme.text(14)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true) }
                if let content { content.font(Theme.text(14)).foregroundStyle(Theme.inkStrong) }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    if let glyph { Glyph(glyph, size: 16).foregroundStyle(iconInk).padding(.top, 2) }
                    VStack(alignment: .leading, spacing: 2) {
                        if let message = message?.nonEmpty { Text(message).fixedSize(horizontal: false, vertical: true) }
                        if let content { content }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(Theme.text(14))
                .foregroundStyle(Theme.inkStrong)
            }
            actionButton.padding(.top, 4)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(tone == .problem ? AnyShapeStyle(Theme.coralWash) : AnyShapeStyle(Theme.wash(color, 10)), in: box)
        .overlay(box.strokeBorder(Theme.mix(color, 55, with: Theme.borderSoft), lineWidth: Theme.borderWidth))
    }

    private var banner: some View {
        let trailing = actionIcon == nil ? "arrow-right" : actionIcon?.nonEmpty
        return VStack(alignment: .leading, spacing: 0) {
            if let headerTitle = title?.nonEmpty {
                CardBandHeader(
                    title: headerTitle,
                    icon: glyph,
                    count: count,
                    tone: color,
                    onDismiss: onDismiss,
                    dismissLabel: dismissLabel
                )
                RowDivider(color: Theme.cardRule(color))
            }
            Group {
                if sizeClass == .regular, content == nil, let actionTitle, let action {
                    HStack(alignment: .center, spacing: 16) {
                        bannerBodyCopy(showsInlineGlyph: title?.nonEmpty == nil)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        PMButton(actionTitle, trailingIcon: trailing, variant: explicitActionVariant ?? .primary, size: .compact, isWorking: isWorking, action: action)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        bannerBodyCopy(showsInlineGlyph: title?.nonEmpty == nil)
                        if let content {
                            content.font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                        }
                        if let actionTitle, let action {
                            PMButton(actionTitle, trailingIcon: trailing, variant: explicitActionVariant ?? .primary, size: .compact, fullWidth: sizeClass != .regular, isWorking: isWorking, action: action)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(
            fill: AnyShapeStyle(Theme.surface),
            accent: Theme.cardEdge(color),
            elevated: true
        )
    }

    @ViewBuilder
    private func bannerBodyCopy(showsInlineGlyph: Bool) -> some View {
        if let message = message?.nonEmpty {
            if showsInlineGlyph, let glyph {
                HStack(alignment: .top, spacing: 10) {
                    Glyph(glyph, size: 16).foregroundStyle(Theme.inkStrong).padding(.top, 2)
                    Text(message)
                        .font(Theme.text(14))
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Text(message)
                    .font(Theme.text(14))
                    .foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 12) {
                if let glyph {
                    BandIcon(icon: glyph, tone: color)
                }
                (Text(title ?? "").font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    + Text(byline.map { " · \($0)" } ?? "").font(Theme.text(14)).foregroundStyle(Theme.inkSoft))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let message = message?.nonEmpty {
                Text(message)
                    .font(Theme.text(14))
                    .foregroundStyle(Theme.inkStrong)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let content { content.font(Theme.text(14)) }
            actionButton
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(fill: AnyShapeStyle(Theme.isUrgent(color) ? Theme.coralWash : Theme.surface), accent: Theme.cardEdge(color))
    }
}

/// A micro-label (web: the eyebrows — 0.62–0.75rem extrabold uppercase, tracked 0.1–0.12em,
/// ink-soft): over a box, a section, a table's column.
struct Eyebrow: View {
    let text: String
    var size: CGFloat = 10.9
    var color: Color = Theme.inkSoft
    var tracking: Double = 0.1

    init(_ text: String, size: CGFloat = 10.9, color: Color = Theme.inkSoft, tracking: Double = 0.1) {
        self.text = text
        self.size = size
        self.color = color
        self.tracking = tracking
    }

    var body: some View {
        Text(text.uppercased()).font(.brandText(size, weight: .heavy)).tracking(size * tracking).foregroundStyle(color)
    }
}

/// A part's heading on the canvas or in a column (web pharmacy-bits `SectionHeading`, a board's
/// stage, a due bucket): an optional state dot, the title (Fredoka 18, or 14 extrabold as a
/// `.label`), a count bubble, a hint under it, and an action below.
struct SectionHeading<Action: View>: View {
    enum Style { case heading, label }
    let title: String
    var count: Int? = nil
    var hint: String? = nil
    var dot: Color? = nil
    var style: Style = .heading
    /// The bubble's fill: muted on the canvas, white on a muted column.
    var bubble: Color = Theme.surfaceMuted
    /// Show the bubble at 0 too (a stage column).
    var showsZero: Bool = false
    @ViewBuilder var action: () -> Action

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    if let dot { Circle().fill(dot).frame(width: 10, height: 10) }
                    Text(title)
                        .font(style == .heading ? .brandHeading(18, relativeTo: .headline) : Theme.text(14, weight: .heavy))
                        .foregroundStyle(Theme.inkStrong)
                        .lineLimit(style == .label ? 1 : nil)
                    if let count, count > 0 || showsZero {
                        Text("\(count)")
                            .font(.brandText(12, weight: .heavy))
                            .monospacedDigit()
                            .foregroundStyle(Theme.inkStrong)
                            .padding(.horizontal, 8)
                            .frame(minWidth: 24, minHeight: style == .heading ? 24 : 20)
                            .background(bubble, in: Capsule())
                    }
                }
                if let hint = hint?.nonEmpty {
                    Text(hint).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
            action()
        }
    }
}

extension SectionHeading where Action == EmptyView {
    init(title: String, count: Int? = nil, hint: String? = nil, dot: Color? = nil, style: Style = .heading, bubble: Color = Theme.surfaceMuted, showsZero: Bool = false) {
        self.init(title: title, count: count, hint: hint, dot: dot, style: style, bubble: bubble, showsZero: showsZero, action: { EmptyView() })
    }
}

/// A bar that fills (web: the setup checklist's 8 pt bar, the day's care 10 pt bar, Finance's
/// `ShareBar`): PAW Blue (or a share's tone) over a track (blue 14%, the muted surface or white);
/// a fixed width or the space it gets.
struct ProgressBar: View {
    /// 0…1.
    let value: Double
    var height: CGFloat = 8
    var width: CGFloat? = nil
    var track: Color? = nil
    var fill: Color = Theme.blue
    var label: String? = nil

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(track.map { AnyShapeStyle($0) } ?? AnyShapeStyle(Theme.wash(Theme.blue, 14)))
                Capsule().fill(fill).frame(width: proxy.size.width * CGFloat(max(0, min(1, value))))
            }
        }
        .frame(width: width, height: height)
        .accessibilityElement()
        .accessibilityLabel(label ?? "")
        .accessibilityValue("\(Int((max(0, min(1, value)) * 100).rounded()))%")
    }
}

/// A tick. `.checkbox` (web `ui/checkbox`): 20, the tick's corners, a 1.5 pt soft-ink edge
/// (red when invalid); on = PAW Blue with a white check, `mixed` = blue with a dash.
/// `.choice` (web location-choice / services-section `Tick`): 24, a 2 pt grey edge, the box's
/// corners (round at that size), blue with a check when on. `.radio` (web `ChoiceGroup`'s
/// mark, a role choice): a 20 circle with a 2 pt grey edge, blue with a 12 check when on.
struct Tick: View {
    enum Style { case checkbox, choice, radio }
    let on: Bool
    var mixed: Bool = false
    var invalid: Bool = false
    var style: Style = .checkbox

    private var size: CGFloat { style == .choice ? 24 : 20 }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: style == .checkbox ? Theme.tickRadius : min(Theme.boxRadius, size / 2), style: .continuous)
        ZStack {
            shape.fill(on || mixed ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.surface))
            shape.strokeBorder(edge, lineWidth: Theme.borderWidth)
            if on {
                Glyph("check", size: style == .radio ? 12 : 14).foregroundStyle(Theme.onBlue)
            } else if mixed {
                Glyph("minus", size: 14).foregroundStyle(Theme.onBlue)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var edge: Color {
        if on || mixed { return Theme.blue }
        if invalid { return Theme.destructive }
        return style == .checkbox ? Theme.inkSoft : Theme.borderSoft
    }
}

// MARK: - People and pets

/// A person or a client: their photo, else the first letters on MIAW yellow
/// at 25% (web: the clients list's 40 pt initials, 14 bold navy).
struct Avatar: View {
    let name: String?
    var imageURL: String? = nil
    var size: CGFloat = 40
    /// The colour washed behind the initials instead of the clients' yellow (a staff role's).
    var tint: Color? = nil

    var body: some View {
        ZStack {
            Circle().fill(Theme.wash(tint ?? Theme.lime, 25))
            Text(NameText.firstLetters(name)).font(.brandText(size * 0.35, weight: .bold)).foregroundStyle(Theme.inkStrong)
            if let url = APIConfig.assetURL(imageURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
                .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// A pet's face (web `PetAvatar`): its photo, else the species' line icon in
/// cocoa on the warm pet-face circle, half the size. Same in dark.
struct PetAvatar: View {
    let name: String?
    var species: String? = nil
    var photoURL: String? = nil
    var size: CGFloat = 40

    private var glyph: String { Self.glyph(for: species) }

    /// The species' line icon (a paw when unknown).
    static func glyph(for species: String?) -> String {
        switch species?.lowercased() {
        case "cat": "cat"
        case "bird": "bird"
        case "fish": "fish"
        case "rabbit": "rabbit"
        case "reptile", "turtle": "turtle"
        case "rodent", "hamster", "rat": "rat"
        case "dog": "dog"
        default: "paw-print"
        }
    }

    var body: some View {
        ZStack {
            Circle().fill(Theme.petFace)
            Glyph(glyph, size: size * 0.5).foregroundStyle(Theme.petFaceInk)
            if let url = APIConfig.assetURL(photoURL) {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() }
                }
                .clipShape(Circle())
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

/// A pet as a chip (the clients list's pets): its 24 face and its name.
struct PetChip: View {
    let name: String
    var species: String? = nil
    var photoURL: String? = nil
    var highlighted: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            PetAvatar(name: name, species: species, photoURL: photoURL, size: 24)
            Text(name).font(.brandText(12, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
        }
        .padding(.leading, 2)
        .padding(.trailing, 10)
        .padding(.vertical, 2)
        .background(highlighted ? AnyShapeStyle(Theme.wash(Theme.blue, 12)) : AnyShapeStyle(Theme.surface), in: Capsule())
        .overlay(Capsule().strokeBorder(highlighted ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
    }
}

// MARK: - Locations

/// Pages that belong to one place (Home, the Agenda, Stays, Rooms,
/// Availability, the register) never mix places: with "Todas las sedes"
/// chosen they ask which one first.
struct RequireLocation<Content: View>: View {
    @EnvironmentObject private var workspace: Workspace
    @ViewBuilder let content: () -> Content

    var body: some View {
        if workspace.allLocationsChosen {
            PageScroll {
                Card {
                    HStack(spacing: 10) {
                        Glyph("layers", size: 20).foregroundStyle(Theme.blue)
                        Text(L("Choose a location")).font(Theme.titleFont).foregroundStyle(Theme.inkStrong)
                    }
                    Text(L("You are looking at every location. This page belongs to one place: its day, its schedule and its register."))
                        .font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
                    ForEach(workspace.memberLocations) { location in
                        Button {
                            workspace.setLocation(location.id)
                            Toast.show(LF("Now showing %@.", location.name))
                        } label: {
                            ListRow(title: location.name, subtitle: location.address, showsChevron: true, leading: {
                                Glyph("map-pin", size: 20).foregroundStyle(Theme.blue)
                            }, trailing: {
                                if location.isPrimary { HueChip(text: L("Main"), hue: .sky) }
                            })
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        } else {
            content()
        }
    }
}

// MARK: - Search

/// The search field used inside pages (lists use `.searchable` where they own the bar).
struct SearchField: View {
    /// `capsule`: a page's or a card toolbar's search (web ProviderToolbarSearchField);
    /// `drawer`: a drawer's search, filled grey until it is used (every search inside a drawer).
    enum Shape { case capsule, drawer }

    let prompt: String
    @Binding var text: String
    var height: CGFloat = 48
    var shape: Shape = .capsule
    var invalid: Bool = false
    @Environment(\.drawerHeadings) private var headings
    @FocusState private var focused: Bool

    private var isDrawer: Bool { shape == .drawer || !headings.isEmpty }

    private var edge: Color {
        if invalid { return Theme.destructive }
        if isDrawer { return focused || !text.isEmpty ? Theme.blue : Theme.surfaceMuted }
        return focused ? Theme.mango : Theme.borderSoft
    }

    var body: some View {
        HStack(spacing: 12) {
            Glyph("search", size: isDrawer ? 20 : 16).foregroundStyle(Theme.inkSoft)
            TextField(prompt, text: $text)
                .font(Theme.bodyFont)
                .foregroundStyle(Theme.inkStrong)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: { Glyph("x", size: 16).foregroundStyle(Theme.inkSoft) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Clear"))
            }
        }
        .padding(.horizontal, 16)
        .frame(height: isDrawer ? max(height, 52) : height)
        .background(isDrawer && !focused && text.isEmpty ? Theme.surfaceMuted : Theme.inputFill, in: Capsule())
        .overlay(Capsule().stroke(edge, lineWidth: Theme.borderWidth))
        .overlay {
            if focused, !isDrawer {
                Capsule()
                    .stroke(Theme.mango.opacity(0.5), lineWidth: Theme.borderWidth)
                    .padding(-3)
            }
        }
        .animation(.easeOut(duration: 0.18), value: focused)
    }
}

/// Waits a moment after typing stops before running `action` (a search).
struct Debounced: ViewModifier {
    let value: String
    var delay: Duration = .milliseconds(250)
    let action: (String) async -> Void

    func body(content: Content) -> some View {
        content.task(id: value) {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await action(value)
        }
    }
}

extension View {
    func debounced(_ value: String, action: @escaping (String) async -> Void) -> some View {
        modifier(Debounced(value: value, action: action))
    }

    /// Reloads when the business or the place changes, or another screen changed data.
    func reloadsOnScope(_ action: @escaping () async -> Void) -> some View {
        modifier(ScopeReload(action: action))
    }
}

/// Takes no room. A `Group` with nothing in it hands `.task` / `.reloadsOnScope` to no view, so a
/// card that loads what decides whether it shows would never load: put this in its empty branch.
struct LoadAnchor: View {
    var body: some View { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
}

private struct ScopeReload: ViewModifier {
    @EnvironmentObject private var workspace: Workspace
    let action: () async -> Void

    func body(content: Content) -> some View {
        content
            .task(id: workspace.scopeVersion) { await action() }
            .onReceive(NotificationCenter.default.publisher(for: .pawMiawDataChanged)) { _ in
                Task { await action() }
            }
    }
}

/// Tell every screen that data changed (they reload on `reloadsOnScope`).
func announceDataChanged() {
    NotificationCenter.default.post(name: .pawMiawDataChanged, object: nil)
}

// MARK: - Cards of a page

/// The standard card with a header row (web: `rounded-card` with a header
/// padded 16/12 over a hairline): an optional icon disc, the title in Fredoka
/// 18, a trailing control; the content below runs edge to edge, so rows and
/// strips can draw their own dividers.
struct SectionCard<Trailing: View, Content: View>: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var accent: Color = Theme.aqua
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                if let icon { BandIcon(icon: icon, tone: accent) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong).lineLimit(2)
                    if let subtitle = subtitle?.nonEmpty { Text(subtitle).font(Theme.text(13)).foregroundStyle(Theme.inkSoft) }
                }
                Spacer(minLength: 8)
                trailing()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .sectionBand(accent)
            RowDivider(color: Theme.cardRule(accent))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

extension SectionCard where Trailing == EmptyView {
    init(_ title: String, subtitle: String? = nil, icon: String? = nil, accent: Color = Theme.aqua, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, icon: icon, accent: accent, trailing: { EmptyView() }, content: content)
    }
}

/// A hairline between the rows of a card.
struct RowDivider: View {
    var color: Color = Theme.borderSoft
    var body: some View { Rectangle().fill(color).frame(height: 1) }
}

/// A "Needs you" card on Home: shares the exact same `CardBandHeader` + `22pt` white surface +
/// edge-to-edge `RowDivider` rows as `BoardSectionCard` and `NoticeCard(.banner)`.
struct NeedsCard<Content: View>: View {
    enum Attention { case none, amber, red }
    let title: String
    let icon: String
    var count: Int? = nil
    var hint: String? = nil
    var tone: Color = Theme.aqua
    var attention: Attention = .none
    /// "3 más": the rows not shown; with `seeAll` it reads "Ver todo · 3 más".
    var more: Int = 0
    var seeAll: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    private var attentionColor: Color? {
        switch attention {
        case .none: nil
        case .amber: Theme.mango
        case .red: Theme.destructive
        }
    }

    private var headerTone: Color { attentionColor ?? tone }

    private var borderAccent: Color? {
        Theme.cardEdge(headerTone)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardBandHeader(title: title, icon: icon, count: count, tone: headerTone)
            RowDivider(color: Theme.cardRule(headerTone))
            if let hint = hint?.nonEmpty {
                Text(hint)
                    .font(Theme.text(13.5, weight: attention == .red ? .semibold : .regular))
                    .foregroundStyle(attention == .red ? Theme.coralText : Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { Rectangle().fill(attention == .red ? Theme.coralWash : Theme.surface) }
                RowDivider()
            }
            VStack(alignment: .leading, spacing: 0) {
                content()
            }
            .environment(\.needsDivider, Theme.borderSoft)
            if more > 0 {
                RowDivider()
                if let seeAll {
                    Button(action: seeAll) {
                        HStack(spacing: 6) {
                            Text("\(L("See all")) · \(LF("%@ more", String(more)))")
                                .font(Theme.text(13.5, weight: .bold))
                                .foregroundStyle(Theme.blue)
                            Spacer(minLength: 8)
                            Glyph("arrow-right", size: 15).foregroundStyle(Theme.blue)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(LF("%@ more", String(more)))
                        .font(Theme.text(13))
                        .foregroundStyle(Theme.inkSoft)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(fill: AnyShapeStyle(Theme.surface), accent: borderAccent, elevated: true)
    }
}

private struct NeedsDividerKey: EnvironmentKey { static let defaultValue: Color = Theme.borderSoft }
extension EnvironmentValues {
    /// The divider colour inside a `NeedsCard`.
    var needsDivider: Color {
        get { self[NeedsDividerKey.self] }
        set { self[NeedsDividerKey.self] = newValue }
    }
}

/// One edge-to-edge row of a `NeedsCard`: full-width untruncated title & hint on iPhone with
/// actions underneath, inline trailing on iPad.
struct NeedsRow<Trailing: View>: View {
    let title: String
    var hint: String? = nil
    /// What this row is missing ("No bill yet"), under its hint.
    var missing: String? = nil
    var icon: String? = nil
    var iconTone: Color = Theme.blue
    var attention: Bool = false
    var first: Bool = false
    var showsChevron: Bool = false
    @ViewBuilder var trailing: () -> Trailing
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var hasTrailing: Bool { Trailing.self != EmptyView.self }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !first { RowDivider() }
            Group {
                if !hasTrailing || sizeClass == .regular {
                    HStack(alignment: .center, spacing: 12) {
                        iconView
                        wordsView.frame(maxWidth: .infinity, alignment: .leading)
                        if hasTrailing {
                            HStack(spacing: 8) { trailing() }
                        }
                        if showsChevron {
                            Glyph("chevron-right", size: 16).foregroundStyle(Theme.inkSoft)
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 12) {
                            iconView
                            wordsView.frame(maxWidth: .infinity, alignment: .leading)
                            if showsChevron {
                                Glyph("chevron-right", size: 16).foregroundStyle(Theme.inkSoft)
                            }
                        }
                        HStack(spacing: 8) {
                            trailing()
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                Rectangle().fill(attention ? Theme.coralWash : Theme.surface)
            }
            .overlay(alignment: .leading) {
                if attention { Rectangle().fill(Theme.destructive).frame(width: 5) }
            }
        }
    }

    @ViewBuilder
    private var iconView: some View {
        if let icon = icon?.nonEmpty {
            BandIcon(icon: icon, tone: attention ? Theme.destructive : iconTone)
        }
    }

    private var wordsView: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.brandHeading(15.5, relativeTo: .subheadline))
                .foregroundStyle(Theme.inkStrong)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let hint = hint?.nonEmpty {
                Text(hint)
                    .font(Theme.text(13.5, weight: attention ? .semibold : .regular))
                    .foregroundStyle(attention ? Theme.coralText : Theme.inkSoft)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let missing = missing?.nonEmpty { Chip.missing(missing).padding(.top, 4) }
        }
    }
}

/// A standalone one-line link card, aligned to the same `NeedsRow` + `22pt` card visual family.
struct LinkLine: View {
    let title: String
    let icon: String
    var hint: String? = nil
    var attention: Bool = false

    var body: some View {
        NeedsRow(title: title, hint: hint, icon: icon, iconTone: Theme.blue, attention: attention, first: true, showsChevron: true) {
            EmptyView()
        }
        .cardSurface(fill: AnyShapeStyle(Theme.surface), accent: attention ? Theme.destructive : nil, elevated: true)
        .contentShape(Rectangle())
    }
}

extension View {
    func sectionBand(_ tone: Color) -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background { Rectangle().fill(Theme.cardBand(tone)) }
    }
}

/// The one icon of a card's band and of a row: a rounded chip washed in its tone. The card's colour lives here.
struct BandIcon: View {
    let icon: String
    var tone: Color = Theme.blue
    var size: CGFloat = 34

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
        Glyph(icon, size: size * 0.47)
            .foregroundStyle(Theme.isUrgent(tone) ? Theme.destructive : Theme.inkStrong)
            .frame(width: size, height: size)
            .background(Theme.wash(tone, 24), in: shape)
            .overlay(shape.strokeBorder(Theme.mix(tone, 50, with: Theme.borderSoft), lineWidth: Theme.borderWidth))
    }
}

/// Shared tinted header band for Home & module section cards: optional 32pt squircle icon badge,
/// Fredoka 17 title, count pill, optional link, and collapsible chevron or dismiss button.
struct CardBandHeader: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var tone: Color = Theme.blue
    var linkTitle: String? = nil
    var link: (() -> Void)? = nil
    var accessory: AnyView? = nil
    var folded: Binding<Bool>? = nil
    var onDismiss: (() -> Void)? = nil
    var dismissLabel: String? = nil

    var body: some View {
        HStack(spacing: 10) {
            if let icon = icon?.nonEmpty { BandIcon(icon: icon, tone: tone) }
            Text(title)
                .font(.brandHeading(17, relativeTo: .headline))
                .foregroundStyle(Theme.inkStrong)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            if let count {
                Text("\(count)").monospacedDigit()
                    .font(.brandText(13, weight: .heavy))
                    .foregroundStyle(tone == Theme.blue || tone == Theme.destructive ? Theme.onBlue : Theme.inkOnBright)
                    .padding(.horizontal, 8)
                    .frame(minWidth: 26, minHeight: 24)
                    .chipSurface(tone)
            }
            if let linkTitle, let link {
                Button(action: link) {
                    HStack(spacing: 2) {
                        Text(linkTitle)
                        Glyph("chevron-right", size: 14)
                    }
                    .font(Theme.text(12, weight: .bold))
                    .foregroundStyle(Theme.blueStrong)
                    .padding(.horizontal, 6)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
            if let accessory { accessory }
            if let onDismiss {
                IconCircleButton(systemImage: "x", label: dismissLabel ?? L("Dismiss"), action: onDismiss)
            }
            if let folded {
                Glyph("chevron-down", size: 16)
                    .rotationEffect(.degrees(folded.wrappedValue ? -90 : 0))
                    .foregroundStyle(Theme.inkStrong)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 48)
        .sectionBand(tone)
        .contentShape(Rectangle())
        .onTapGesture { if let folded { withAnimation(.easeOut(duration: 0.2)) { folded.wrappedValue.toggle() } } }
        .accessibilityAddTraits(folded == nil ? .isHeader : .isButton)
        .accessibilityHint(folded.map { $0.wrappedValue ? LF("Show %@", title) : LF("Hide %@", title) } ?? "")
    }
}

/// A board group with a tinted heading and its own rows. Supply a binding for collapsible groups.
struct BoardSectionCard<Content: View>: View {
    let title: String
    var icon: String? = nil
    var count: Int? = nil
    var tone: Color = Theme.blue
    var linkTitle: String? = nil
    var link: (() -> Void)? = nil
    var accessory: AnyView? = nil
    var folded: Binding<Bool>? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        ListCard {
            CardBandHeader(title: title, icon: icon, count: count, tone: tone, linkTitle: linkTitle, link: link,
                           accessory: accessory, folded: folded)
            if folded?.wrappedValue != true {
                RowDivider(color: Theme.cardRule(tone))
                content()
            }
        }
    }
}

/// A row of a board or list on a wash of its state's colour with a 5 pt edge of it (plain
/// once it is over; web `VisitRow` geometry): an 84 pt time column (Fredoka 15.2 time, an 11.2 bold
/// state word), then the rest, then an optional chevron.
struct EdgeRow<Content: View>: View {
    var edge: Color = Theme.borderSoft
    var time: String? = nil
    var timeNote: String? = nil
    var timeNoteColor: Color? = nil
    var showsChevron: Bool = false
    var dimmed: Bool = false
    @ViewBuilder let content: () -> Content
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .regular {
                HStack(alignment: .center, spacing: 12) {
                    if time != nil || timeNote != nil { column }
                    content()
                    if showsChevron { Glyph("chevron-right", size: 16).foregroundStyle(Theme.inkSoft) }
                }
            } else {
                // A phone (owner, 29 Nov 2026): the time and the state span edge-to-edge on their own line,
                // so the status chip sits flush at the right end and everything under it starts at the left edge.
                VStack(alignment: .leading, spacing: 10) {
                    if time != nil || timeNote != nil {
                        line.frame(maxWidth: .infinity)
                    }
                    HStack(alignment: .center, spacing: 12) {
                        content()
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if showsChevron { Glyph("chevron-right", size: 16).foregroundStyle(Theme.inkSoft) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.leading, sizeClass == .regular ? 13 : 16)
        .padding(.trailing, sizeClass == .regular ? 12 : 16)
        .padding(.vertical, sizeClass == .regular ? 12 : 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        // A rectangle of its own: given the bare style, a row that is a link rounds it.
        .background { Rectangle().fill(Theme.isUrgent(edge) ? Theme.coralWash : Theme.surface) }
        .overlay(alignment: .leading) { Rectangle().fill(edge).frame(width: 5) }
        .opacity(dimmed ? 0.75 : 1)
        .contentShape(Rectangle())
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(time ?? "—").font(.brandHeading(15.2)).monospacedDigit().foregroundStyle(Theme.inkStrong).lineLimit(1)
            // Only the deep colours are read as words; the pale ones stay on the edge and the ground.
            if let timeNote { Text(timeNote).font(Theme.text(11.2, weight: .bold)).foregroundStyle(noteInk).lineLimit(2) }
        }
        .frame(width: 84, alignment: .leading)
    }

    private var noteInk: Color {
        let tone = timeNoteColor ?? edge
        if tone == Theme.destructive { return Theme.coralText }
        return tone == Theme.blue ? Theme.blueStrong : Theme.inkStrong
    }

    private var line: some View {
        let tone = timeNoteColor ?? edge
        return HStack(spacing: 8) {
            if let time {
                Text(time).font(.brandHeading(16)).monospacedDigit().foregroundStyle(Theme.inkStrong).lineLimit(1).fixedSize()
            }
            Spacer(minLength: 0)
            if let timeNote {
                // The state's colour is the dot and the wash; the words stay readable on it.
                HStack(spacing: 6) {
                    Circle().fill(tone).frame(width: 8, height: 8)
                    Text(timeNote).font(Theme.text(12.5, weight: .bold)).foregroundStyle(tone == Theme.destructive ? Theme.destructive : Theme.inkStrong).lineLimit(1)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                // White on the row's wash, edged in its colour.
                .chipSurface(Theme.surface, edge: tone)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// What an `EdgeRow` says. On a phone: the picture beside its two lines and nothing else, then
/// the facts and the next step, each from the edge. On a wide screen: one line, the facts under
/// the words and the step at the end.
struct EdgeRowBody<Picture: View, Words: View, Facts: View, Step: View>: View {
    @ViewBuilder let picture: () -> Picture
    @ViewBuilder let words: () -> Words
    @ViewBuilder let facts: () -> Facts
    @ViewBuilder let step: () -> Step
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .regular {
            HStack(alignment: .center, spacing: 12) {
                picture()
                VStack(alignment: .leading, spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) { words() }
                    facts()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                step()
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 12) {
                    picture()
                    VStack(alignment: .leading, spacing: 2) { words() }
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                facts()
                step()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension EdgeRowBody where Step == EmptyView {
    init(@ViewBuilder picture: @escaping () -> Picture, @ViewBuilder words: @escaping () -> Words, @ViewBuilder facts: @escaping () -> Facts) {
        self.init(picture: picture, words: words, facts: facts, step: { EmptyView() })
    }
}
