//
//  ModuleHeader.swift
//  PawMiawNegocios
//
//  The shared iOS hero. It shows the page's media or icon, its actions and
//  its stats. The expanded summary opens by default on iPad. The folded
//  layout shows the same stats as chips and remembers the choice per page.
//
//  On an opened page its name goes in the page's bar (`PageBar`): on a phone the photo, the name, one
//  line and the round buttons live there and the card starts with its chips; on an iPad the card stays
//  whole and the bar's wordmark gives way to the photo and the name once the card is scrolled past.
//

import SwiftUI

/// The bar of the opened page a header is on; nil on a section's own page and in a drawer.
struct PageBar: Equatable {
    /// A phone's: the header's name is always in it.
    let phone: Bool
    /// Where the bar ends, down the window.
    let bottom: CGFloat
    /// The page's width: iOS centres what a bar holds at its own size, so it asks for all of it and
    /// gets what the back button leaves.
    let width: CGFloat
}

/// Back to the page's top (`PageScroll`): what a button in the bar opens is up there.
struct PageToTop {
    let action: () -> Void
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    @Entry var pageBar: PageBar? = nil
    @Entry var pageToTop: PageToTop? = nil
}

/// The page has a header, and it is what the bar shows.
struct HeaderInBar: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The wordmark beside an iPad's back button, where the name comes once the header is scrolled past.
struct BarWordmark: View {
    var body: some View {
        Image("Wordmark").resizable().scaledToFit().frame(height: 26)
            .accessibilityLabel("PawMiaw")
    }
}

/// One line of the bar, which says when it didn't fit.
private struct BarText: View {
    let text: String
    let font: Font
    let color: Color
    @Binding var cut: Bool
    @State private var shown: CGFloat = 0
    @State private var whole: CGFloat = 0

    var body: some View {
        Text(text).font(font).foregroundStyle(color).lineLimit(1)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shown = $0; check() }
            .background(alignment: .leading) {
                Text(text).font(font).lineLimit(1).fixedSize().hidden()
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { whole = $0; check() }
            }
    }

    private func check() {
        guard shown > 0, whole > 0 else { return }
        cut = whole > shown + 1
    }
}

/// The round icon well every provider card and header uses (web `IconBadge`;
/// the provider workspace draws them round).
struct IconBadge: View {
    enum Ink { case onAccent, strong, accent }

    let icon: String
    var accent: Color = Theme.blue
    var size: CGFloat = 44
    var iconSize: CGFloat? = nil
    var ink: Ink = .onAccent
    /// A wash of the accent (an empty state's well, a card's icon) instead of the solid fill.
    var washPercent: Double? = nil

    var body: some View {
        ZStack {
            if let washPercent {
                Circle().fill(Theme.wash(accent, washPercent))
            } else {
                Circle().fill(accent)
                Circle().strokeBorder(accent, lineWidth: Theme.borderWidth)
            }
            Glyph(icon, size: iconSize ?? (size * 0.45))
                .foregroundStyle(inkColor)
        }
        .frame(width: size, height: size)
    }

    private var inkColor: Color {
        switch ink {
        case .onAccent:
            accent == Theme.lime || accent == Theme.mango || accent == Theme.butter ? Theme.inkOnBright : Theme.onBlue
        case .strong: washPercent != nil ? Theme.inkStrong : Theme.inkOnBright
        case .accent: accent
        }
    }
}

/// One number in a module header (web `ProviderModuleStat`).
struct ModuleStat: Identifiable {
    let id: String
    let label: String
    let value: String
    var hint: String? = nil
    var icon: String
    var accent: Color = Theme.blue
    /// The number needs acting on (low stock, requests): it reads red.
    var attention: Bool = false
    /// A filter that is on.
    var active: Bool = false
    /// Quieter: a step still to come, nothing in it yet.
    var muted: Bool = false
    /// Makes the stat a filter.
    var action: (() -> Void)? = nil

    init(_ id: String, label: String, value: String, hint: String? = nil, icon: String, accent: Color = Theme.blue, attention: Bool = false, active: Bool = false, muted: Bool = false, action: (() -> Void)? = nil) {
        self.id = id
        self.label = label
        self.value = value
        self.hint = hint
        self.icon = icon
        self.accent = accent
        self.attention = attention
        self.active = active
        self.muted = muted
        self.action = action
    }
}

struct ModuleHeader<Actions: View, Footer: View>: View {
    let icon: String
    let title: String
    var subtitle: String? = nil
    /// The one line under the name in a phone's bar, where the subtitle is too long for it or says
    /// something else first (whose pet it is). The whole subtitle is then in the opened card.
    var barLine: String? = nil
    var accent: Color = Theme.blue
    /// A photo in place of the icon (a pet, a person).
    var media: AnyView? = nil
    /// Badges beside the title (a client's status, a record's state, a patient's triage): wraps
    /// under the title on a phone.
    var titleAccessory: AnyView? = nil
    /// A round button beside the fold's (Home's "choose a day").
    var tool: AnyView? = nil
    /// What the tool opens, right under the title, folded or not: it stays where it is whatever
    /// the rest of the header says (Home's week).
    var drawer: AnyView? = nil
    var stats: [ModuleStat] = []
    /// `row`: the actions get a line of their own under the title (a page with many).
    var actionsOnRow: Bool = false
    /// The key the folded state is remembered under (the page).
    var storageKey: String? = nil
    @ViewBuilder var actions: () -> Actions
    @ViewBuilder var footer: () -> Footer

    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The fold chosen by a tap on this screen; nil until then.
    @State private var tapped: Bool? = nil
    @State private var gridWidth: CGFloat = 0
    @Environment(\.pageBar) private var pageBar
    @Environment(\.pageToTop) private var pageToTop
    @Environment(\.menuStripEdge) private var stripEdge
    @State private var titleCut = false
    @State private var lineCut = false
    /// An iPad's: the card's name has gone under the bar.
    @State private var passed = false
    /// A phone's card with its name in the bar and nothing else to say isn't drawn.
    @State private var faceHeight: CGFloat?
    @State private var footerHeight: CGFloat?
    /// The open card's words over its numbers: none, no room for them.
    @State private var openFace: CGFloat = 1

    /// The name is in the page's bar, not in the card.
    private var inBar: Bool { pageBar?.phone == true }
    /// A sentence ("Confirm, propose other dates or decline.") is for the opened card: the bar would only cut it.
    private var shownBarLine: String? {
        if let barLine { return barLine.nonEmpty }
        guard let subtitle = subtitle?.nonEmpty, !subtitle.hasSuffix(".") || subtitle.count < 32 else { return nil }
        return subtitle
    }
    /// The bar doesn't say all of the subtitle: the opened card does.
    private var subtitleInCard: Bool { subtitle?.nonEmpty != nil && (!inBar || lineCut || shownBarLine != subtitle?.nonEmpty) }
    private var bare: Bool {
        guard inBar, (footerHeight ?? 1) < 1 else { return false }
        return collapsed ? (faceHeight ?? 1) < 1 : openFace < 1 && stats.isEmpty && (!actionsOnRow || Actions.self == EmptyView.self)
    }

    private var wide: Bool { sizeClass == .regular }

    private var foldKey: String? { storageKey.map { "header-collapsed:\($0)" } }

    private var canCollapse: Bool { !stats.isEmpty || subtitleInCard }

    /// Folded or open (web provider-module-header.tsx): what the person chose for this page
    /// (remembered once they fold or open it), else the screen's default — folded on an
    /// iPhone, open on an iPad. Read while drawing, so a phone never shows it open first.
    private var collapsed: Bool {
        guard canCollapse else { return false }
        if let tapped { return tapped }
        if let foldKey, let stored = UserDefaults.standard.object(forKey: foldKey) as? Bool { return stored }
        return !wide
    }

    private func setCollapsed(_ value: Bool) {
        withAnimation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.34)) { tapped = value }
        if let foldKey { UserDefaults.standard.set(value, forKey: foldKey) }
        if inBar, !value { pageToTop?() }
    }

    var body: some View {
        VStack(spacing: 0) {
            if collapsed { folded } else { open }
            VStack(spacing: 0) { footer() }
                .background { Rectangle().fill(Theme.surface) }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { footerHeight = $0 }
        }
        .moduleHeroSurface()
        .frame(height: bare ? 0 : nil)
        .opacity(bare ? 0 : 1)
        .accessibilityHidden(bare)
        .onGeometryChange(for: Bool.self) { [bottom = pageBar?.bottom ?? 0] in $0.frame(in: .global).minY + 60 < bottom } action: { passed = $0 }
        .onChange(of: drawer != nil) { _, opened in if inBar, opened { pageToTop?() } }
        .preference(key: HeaderInBar.self, value: pageBar != nil)
        .toolbar {
            if let pageBar {
                ToolbarItem(placement: .principal) {
                    ZStack(alignment: .leading) {
                        // An iPad's bar is never empty: the wordmark until the name takes its place.
                        if !pageBar.phone { BarWordmark().opacity(passed ? 0 : 1).accessibilityHidden(passed) }
                        barIdentity(phone: pageBar.phone)
                            .opacity(pageBar.phone || passed ? 1 : 0)
                            .accessibilityHidden(!pageBar.phone && !passed)
                    }
                    .animation(.easeOut(duration: 0.18), value: passed)
                }
            }
        }
    }

    // MARK: In the bar

    private func barIdentity(phone: Bool) -> some View {
        HStack(spacing: 10) {
            barLead
            VStack(alignment: .leading, spacing: 0) {
                BarText(text: title, font: .brandHeading(18, relativeTo: .headline), color: Theme.inkStrong, cut: $titleCut)
                    .accessibilityAddTraits(.isHeader)
                if let line = shownBarLine {
                    BarText(text: line, font: .brandText(12.5, weight: .semibold), color: Theme.inkSoft, cut: $lineCut)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if phone { buttons }
        }
        // Beside the closed fold's strip the bar runs to its very edge.
        .padding(.trailing, stripEdge == .trailing ? 16 : 0)
        .frame(idealWidth: pageBar?.width, maxWidth: .infinity, alignment: .leading)
        // The bar is as tall as iOS makes it: its words grow only as far as they fit.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }

    /// The same photo; without one, the icon on its own pale colour (the bar has no hero behind it).
    @ViewBuilder private var barLead: some View {
        if let media {
            // Drawn at the size the card gives it, then made to fit.
            let drawn: CGFloat = wide ? 56 : 36
            media.frame(width: drawn, height: drawn).clipShape(Circle())
                .scaleEffect(36 / drawn).frame(width: 36, height: 36)
        } else {
            Glyph(icon, size: 18).foregroundStyle(Theme.inkStrong)
                .frame(width: 36, height: 36)
                .background(Theme.wash(accent, 30), in: Circle())
        }
    }

    /// The whole name, when the bar cut it.
    @ViewBuilder private var cutTitle: some View {
        if titleCut {
            Text(title).font(.brandHeading(18, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                .fixedSize(horizontal: false, vertical: true).movesWithDay()
        }
    }

    private func drawerCard(_ drawer: AnyView) -> some View {
        drawer.padding(6)
            .cardSurface(accent: Theme.heroOutline.opacity(0.45), box: true, elevated: false, bordered: true)
    }

    private func heading(_ size: CGFloat) -> some View {
        Text(title)
            .font(.brandHeading(size, relativeTo: .title2))
            .foregroundStyle(Theme.inkStrong)
            .lineLimit(2)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: Open

    private var open: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if wide {
                    wideHeader {
                        HStack(alignment: .center, spacing: 16) {
                            lead(size: 56)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(alignment: .center, spacing: 10) {
                                    heading(24)
                                    if let titleAccessory { titleAccessory }
                                }
                                if let subtitle = subtitle?.nonEmpty {
                                    Text(subtitle).font(.brandText(14, weight: .medium)).foregroundStyle(Theme.inkStrong)
                                }
                            }
                        }
                        .movesWithDay()
                    }
                    if let drawer { drawerCard(drawer).transition(.opacity) }
                } else {
                    if inBar {
                        cutTitle
                    } else {
                        HStack(alignment: .center, spacing: 12) {
                            HStack(alignment: .center, spacing: 12) {
                                lead(size: 36)
                                heading(20)
                            }
                            .movesWithDay()
                            Spacer(minLength: 8)
                            buttons
                        }
                    }
                    if let drawer { drawerCard(drawer).transition(.opacity) }
                    if let titleAccessory {
                        FlowLayout(spacing: 6) { titleAccessory }
                            .padding(.top, inBar ? 0 : -4)
                            .movesWithDay()
                    }
                    if subtitleInCard, let subtitle = subtitle?.nonEmpty {
                        Text(subtitle).font(.brandText(13, weight: .medium)).foregroundStyle(Theme.inkStrong).lineLimit(inBar ? nil : 2)
                            .padding(.top, inBar ? 0 : -4)
                            .movesWithDay()
                    }
                    if !actionsOnRow, Actions.self != EmptyView.self { actionRow(wraps: true) }
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { openFace = $0 }
            .padding(.horizontal, wide ? 24 : 16)
            .padding(.vertical, inBar && openFace < 1 ? (actionsOnRow ? 6 : 0) : wide ? 16 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)

            if actionsOnRow, Actions.self != EmptyView.self {
                actionRow(wraps: true)
                    .padding(.horizontal, wide ? 24 : 16)
                    .padding(.bottom, 12)
            }

            if !stats.isEmpty {
                Rectangle().fill(Theme.borderSoft).frame(height: 1)
                statGrid.movesWithDay()
            }
        }
    }

    @ViewBuilder
    private func lead(size: CGFloat) -> some View {
        if let media {
            media
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
        } else {
            badge(size: size)
                .shadow(color: Theme.navy.opacity(0.08), radius: 1, y: 1)
        }
    }

    /// A white well keeps pale and bright module accents readable on the hero.
    private func badge(size: CGFloat) -> some View {
        let iconSize: CGFloat = size >= 56 ? 24 : 18
        return Glyph(icon, size: iconSize)
            .foregroundStyle(accent == Theme.blue ? AnyShapeStyle(Theme.blueFixed) : AnyShapeStyle(Theme.mix(accent, 40, with: Theme.inkOnBright)))
            .frame(width: size, height: size)
            .background(Color.white, in: Circle())
    }

    private func actionRow(wraps: Bool) -> some View {
        Group {
            if wraps {
                FlowLayout(spacing: 8) { actions() }
            } else {
                HStack(spacing: 8) { actions() }
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
        .environment(\.headerButtons, true)
        .environment(\.onModuleHero, true)
        .movesWithDay()
    }

    @ViewBuilder
    private func wideHeader(@ViewBuilder lead: () -> some View) -> some View {
        if actionsOnRow || Actions.self == EmptyView.self {
            wideTitleRow(lead: lead)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    lead().frame(minWidth: 180, alignment: .leading)
                    Spacer(minLength: 0)
                    actionRow(wraps: false)
                    buttons
                }
                VStack(alignment: .leading, spacing: 8) {
                    wideTitleRow(lead: lead)
                    actionRow(wraps: true)
                }
            }
        }
    }

    private func wideTitleRow(@ViewBuilder lead: () -> some View) -> some View {
        HStack(spacing: 12) {
            lead()
            Spacer(minLength: 0)
            buttons
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            if let tool { tool }
            if canCollapse { toggleButton }
        }
        .environment(\.onModuleHero, true)
    }

    private var toggleButton: some View {
        IconCircleButton(systemImage: collapsed ? "chevron-down" : "chevron-up",
                         label: collapsed ? L("Show summary") : L("Hide summary")) {
            setCollapsed(!collapsed)
        }
    }

    // MARK: Numbers

    /// The tiles in a row. Wide, as many as fit with no word of theirs cut, and rows of the same
    /// length: six that don't fit in one row are three and three, never five and one.
    private var statColumns: Int {
        guard wide else { return stats.count == 3 ? 3 : 2 }
        guard gridWidth > 0 else { return max(1, min(stats.count, 5)) }
        let fit = max(1, Int((gridWidth + 1) / (narrowestTile + 1)))
        let rows = (stats.count + fit - 1) / fit
        return max(1, (stats.count + rows - 1) / max(1, rows))
    }

    /// The icon, the paddings and the longest word of the labels.
    private var narrowestTile: CGFloat {
        let base = UIFont(name: BrandFonts.textPostScriptName(for: .heavy), size: 10.5) ?? .systemFont(ofSize: 10.5, weight: .heavy)
        let font = UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
        let words = stats.flatMap { $0.label.uppercased().split(separator: " ").map(String.init) }
        let longest = words.map { ($0 as NSString).size(withAttributes: [.font: font, .kern: 1.05]).width }.max() ?? 0
        return max(124, 70 + longest.rounded(.up))
    }

    private var statGrid: some View {
        let columns = statColumns
        let rows = stride(from: 0, to: stats.count, by: columns).map { Array(stats[$0..<min($0 + columns, stats.count)]) }
        return VStack(spacing: 1) {
            ForEach(rows.indices, id: \.self) { index in
                HStack(spacing: 1) {
                    ForEach(rows[index]) { stat in
                        StatCell(stat: stat, dense: stats.count == 3 && !wide, wide: wide)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .background { Theme.borderSoft }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { gridWidth = $0 }
    }

    // MARK: Folded

    private var folded: some View {
        VStack(alignment: .leading, spacing: 10) {
            if wide {
                wideHeader { foldedTitle }
            } else {
                if inBar {
                    cutTitle
                } else {
                    HStack(spacing: 12) {
                        foldedTitle
                        Spacer(minLength: 8)
                        buttons
                    }
                }
            }
            if let drawer { drawerCard(drawer).transition(.opacity) }
            if let titleAccessory {
                FlowLayout(spacing: 6) { titleAccessory }
            }
            if !stats.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) { ForEach(stats) { StatChip(stat: $0) } }
                        .padding(.horizontal, 16)
                }
                .mask(
                    HStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14)
                    }
                )
                .movesWithDay()
                .padding(.horizontal, -16)
            }
            if (!wide || actionsOnRow), Actions.self != EmptyView.self {
                actionRow(wraps: true)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { faceHeight = $0 }
        .padding(.horizontal, wide ? 20 : 16)
        .padding(.vertical, inBar ? 12 : 10)
    }

    private var foldedTitle: some View {
        HStack(spacing: 12) {
            if media != nil { lead(size: wide ? 40 : 36) }
            Button {
                setCollapsed(false)
            } label: {
                HStack(spacing: 12) {
                    if media == nil { lead(size: wide ? 40 : 36) }
                    heading(20)
                }
            }
            .buttonStyle(.plain)
        }
        .movesWithDay()
    }
}

extension View {
    /// The blue hero frame also supports persistent, compact toolbars such as the chat bar.
    func moduleHeroSurface() -> some View {
        background {
            Rectangle().fill(Theme.heroFill)
                .overlay(alignment: .bottomTrailing) {
                    Glyph("paw-print", size: 84)
                        .foregroundStyle(Theme.heroOutline.opacity(0.16))
                        .rotationEffect(.degrees(-14))
                        .offset(x: 2, y: 22)
                        .accessibilityHidden(true)
                }
        }
        .cardSurface(fill: AnyShapeStyle(Color.clear), accent: Theme.heroOutline)
    }
}

extension ModuleHeader where Footer == EmptyView {
    init(icon: String, title: String, subtitle: String? = nil, barLine: String? = nil, accent: Color = Theme.blue, media: AnyView? = nil, titleAccessory: AnyView? = nil, tool: AnyView? = nil, drawer: AnyView? = nil, stats: [ModuleStat] = [], actionsOnRow: Bool = false, storageKey: String? = nil, @ViewBuilder actions: @escaping () -> Actions) {
        self.init(icon: icon, title: title, subtitle: subtitle, barLine: barLine, accent: accent, media: media, titleAccessory: titleAccessory, tool: tool, drawer: drawer, stats: stats, actionsOnRow: actionsOnRow, storageKey: storageKey, actions: actions, footer: { EmptyView() })
    }
}

extension ModuleHeader where Actions == EmptyView, Footer == EmptyView {
    init(icon: String, title: String, subtitle: String? = nil, barLine: String? = nil, accent: Color = Theme.blue, media: AnyView? = nil, titleAccessory: AnyView? = nil, tool: AnyView? = nil, drawer: AnyView? = nil, stats: [ModuleStat] = [], storageKey: String? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle, barLine: barLine, accent: accent, media: media, titleAccessory: titleAccessory, tool: tool, drawer: drawer, stats: stats, actionsOnRow: false, storageKey: storageKey, actions: { EmptyView() }, footer: { EmptyView() })
    }
}

/// A stat tile in the open header.
private struct StatCell: View {
    let stat: ModuleStat
    let dense: Bool
    let wide: Bool

    var body: some View {
        if let action = stat.action {
            Button(action: action) { tile }.buttonStyle(.plain)
                .accessibilityAddTraits(stat.active ? .isSelected : [])
        } else {
            tile
        }
    }

    private var tile: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: wide ? 8 : 6) {
                if !dense {
                    Glyph(stat.icon, size: wide ? 14 : 12)
                        .foregroundStyle(.white)
                        .frame(width: wide ? 28 : 20, height: wide ? 28 : 20)
                        .background(Theme.vivid(stat.accent), in: Circle())
                }
                Text(stat.label.uppercased())
                    .font(.brandText(wide ? 10.5 : 9.6, weight: .heavy))
                    .tracking(wide ? 1.05 : 0.4)
                    .foregroundStyle(Theme.inkSoft)
                    .lineLimit(wide ? 3 : 2)
                    .padding(.top, wide ? 6 : 2)
            }
            .opacity(stat.muted ? 0.55 : 1)
            Text(stat.value)
                .font(.brandHeading(wide ? 24 : 18, relativeTo: .title3))
                .foregroundStyle(stat.attention ? Theme.destructive : Theme.inkStrong)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .padding(.top, wide ? 8 : 4)
                .opacity(stat.muted ? 0.55 : 1)
            if let hint = stat.hint?.nonEmpty {
                Text(hint)
                    .font(.brandText(wide ? 12 : 11.2))
                    .foregroundStyle(Theme.inkSoft)
                    .lineLimit(wide ? 2 : 1)
                    .padding(.top, 2)
                    .opacity(stat.muted ? 0.55 : 1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, wide ? 16 : 12)
        .padding(.vertical, wide ? 14 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background { Rectangle().fill(stat.active ? AnyShapeStyle(Theme.wash(Theme.surfaceMuted, 70)) : AnyShapeStyle(Theme.surface)) }
        .overlay(alignment: .bottom) {
            Rectangle().fill(stat.accent).frame(height: 3).opacity(stat.active ? 1 : 0)
        }
        .contentShape(Rectangle())
    }
}

/// A stat folded to one line: its dot, label and value.
private struct StatChip: View {
    let stat: ModuleStat

    var body: some View {
        if let action = stat.action {
            Button(action: action) { chip }.buttonStyle(.plain)
        } else {
            chip
        }
    }

    private var chip: some View {
        HStack(spacing: 6) {
            ChipDot(dotColor)
            Text(stat.label).font(.brandText(12, weight: .bold)).foregroundStyle(ink).lineLimit(1)
            Text(stat.value).font(.brandText(14, weight: .heavy)).monospacedDigit().foregroundStyle(valueInk).lineLimit(1)
                .padding(.horizontal, stat.attention ? 7 : 0)
                .background { if stat.attention { Capsule().fill(Theme.coral) } }
        }
        .opacity(stat.muted ? 0.6 : 1)
        .padding(.horizontal, 12)
        .frame(minHeight: 32)
        .chipSurface(stat.active ? Theme.heroOutline : Theme.surface,
                     edge: stat.active ? Theme.heroOutline : Theme.heroOutline.opacity(0.4))
        .accessibilityAddTraits(stat.active ? .isSelected : [])
    }

    private var dotColor: Color {
        if stat.active { return .white }
        return stat.accent == Theme.blue ? Theme.heroOutline : stat.accent
    }

    private var ink: Color { stat.active ? .white : Theme.inkStrong }
    private var valueInk: Color { stat.attention ? .white : ink }
}

private struct ModuleHeroKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Applied only to controls that sit on the blue hero.
    var onModuleHero: Bool {
        get { self[ModuleHeroKey.self] }
        set { self[ModuleHeroKey.self] = newValue }
    }
}

// MARK: - Header buttons

private struct HeaderButtonsKey: EnvironmentKey { static let defaultValue = false }

extension EnvironmentValues {
    /// Inside a module header: every `PMButton` is the header's 36 pt size.
    var headerButtons: Bool {
        get { self[HeaderButtonsKey.self] }
        set { self[HeaderButtonsKey.self] = newValue }
    }
}
