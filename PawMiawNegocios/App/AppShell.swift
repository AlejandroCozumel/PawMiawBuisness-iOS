//
//  AppShell.swift
//  PawMiawNegocios
//
//  The workspace's frame, as the web draws it (provider-shell.tsx). On a
//  phone: one white top bar (the sidebar button, the PawMiaw wordmark, the
//  bell) and the sidebar sliding in from the left with every page, grouped
//  OPERACIÓN · COBROS · NEGOCIO; there is no tab bar. On an iPad the same
//  sidebar stays docked beside the page, whole or as a rail of icons.
//  On a folding phone (iPhone Duo): open, docked on the left as on an iPad;
//  closed, its icons sit in the strip iOS keeps at the screen's side for the
//  clock (`MenuStrip`), and the whole menu slides out from that side.
//  It is one frame for all of them: opening or closing the phone moves the
//  menu and leaves the page, and whatever is being typed on it, where it was.
//

import SwiftUI
import UIKit.UIGestureRecognizerSubclass

struct AppShell: View {
    @EnvironmentObject private var workspace: Workspace
    @StateObject private var badges = Badges()
    @State private var section: ProviderSection = SetupArrival.section ?? .launchSection
    @State private var unsaved = TeamUnsavedEdits()
    @State private var pendingLeave: PendingTeamLeave?

    var body: some View {
        WorkspaceFrame(section: section, choose: chooseSection)
        .environment(\.reportTeamUnsavedChange) { editor, change in unsaved.report(editor, change) }
        .environment(\.pendingTeamChange) { unsaved.pending }
        .environment(\.leaveTeamEditor, navigate)
        .asksToLeave($pendingLeave)
        // A paused business an owner or admin reads: the strip stays across every page.
        .safeAreaInset(edge: .top, spacing: 0) { WorkspaceReadOnlyStrip() }
        .environmentObject(badges)
        .task(id: workspace.scopeVersion) {
            while !Task.isCancelled {
                await badges.refresh(workspace)
                try? await Task.sleep(for: .seconds(60))
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .pawMiawDataChanged)) { _ in
            Task { await badges.refresh(workspace) }
        }
    }

    private func chooseSection(_ next: ProviderSection) {
        guard next != section else { return }
        navigate {
            // Another section closes every page of this one.
            unsaved.clear()
            section = next
        }
    }

    private func navigate(_ action: @escaping () -> Void) {
        if let change = unsaved.pending { pendingLeave = PendingTeamLeave(change: change, action: action) }
        else { action() }
    }
}

// MARK: - Opening the sidebar

struct OpenSidebarAction {
    let action: (() -> Void)?
    func callAsFunction() { action?() }
}

private struct OpenSidebarKey: EnvironmentKey { static let defaultValue = OpenSidebarAction(action: nil) }

extension EnvironmentValues {
    /// Slides the sidebar in (phone); nil where it is docked.
    var openSidebar: OpenSidebarAction {
        get { self[OpenSidebarKey.self] }
        set { self[OpenSidebarKey.self] = newValue }
    }
}

/// The iPad's sidebar, whole or as a rail of icons (web `collapsible="icon"`).
struct SidebarRail {
    /// Only the icons: names and groups' titles are left out, the numbers sit on their corners.
    var collapsed = false
    /// Turns one into the other; nil where the sidebar isn't docked (the phone's slides in whole).
    var toggle: (() -> Void)? = nil
    /// On a closed folding phone's blue strip: darker icons.
    var onStrip = false
}

extension EnvironmentValues {
    @Entry var sidebarRail = SidebarRail()
}

// MARK: - The frame

/// The menu and the pages. Where the menu goes depends on the room:
/// docked on the left (iPad, an open folding phone), as icons in the clock's strip with the whole
/// menu behind them (a closed folding phone), or sliding in from the left (every other phone).
private struct WorkspaceFrame: View {
    let section: ProviderSection
    let choose: (ProviderSection) -> Void
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.systemStripEdge) private var stripEdge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("pawmiaw.negocios.sidebar.collapsed") private var collapsed = false
    @State private var open = false
    /// While a finger moves the sidebar: how far out it is, 0 (hidden) to 1 (all out).
    @State private var pull: CGFloat?
    /// Keeps each visited section's NavigationStack & scroll state alive when switching via the menu.
    @State private var visited: [ProviderSection] = []
    @State private var stripWidth: CGFloat = 0
    /// The sections with a page opened over their own.
    @State private var covered: Set<ProviderSection> = []

    private static let width: CGFloat = 288
    private var docked: Bool { sizeClass == .regular }
    private var strip: HorizontalEdge? { docked ? nil : stripEdge }
    /// The side the menu slides in from.
    private var side: HorizontalEdge { strip ?? .leading }
    private var out: CGFloat { side == .leading ? 1 : -1 }
    private var shown: CGFloat { docked ? 0 : pull ?? (open ? 1 : 0) }
    private var mounted: [ProviderSection] { visited.contains(section) ? visited : visited + [section] }

    var body: some View {
        ZStack(alignment: side == .leading ? .leading : .trailing) {
            HStack(spacing: 0) {
                if docked { DockedSidebar(selection: section, choose: choose, collapsed: collapsed, toggle: fold) }
                pages
            }
            if !docked { drawer }
        }
        .overlay { if let strip { MenuStrip(edge: strip, selection: section, open: open, pushed: covered.contains(section), toggle: { settle(opened: !open) }, choose: pick) } }
        .background(Theme.canvas.ignoresSafeArea())
        .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.trailing + $0.safeAreaInsets.leading } action: { stripWidth = $0 }
        .onAppear { if !visited.contains(section) { visited.append(section) } }
        .onChange(of: section) { _, next in if !visited.contains(next) { visited.append(next) } }
        .onChange(of: workspace.current?.clinicId) { _, _ in visited = [section]; covered = [] }
        .onChange(of: docked) { _, _ in open = false; pull = nil }
    }

    private var pages: some View {
        ZStack {
            ForEach(mounted) { item in
                let isActive = item == section
                NavigationStack {
                    SectionView(section: item)
                        .providerRoutes()
                        .toolbar(.hidden, for: .navigationBar)
                        .safeAreaInset(edge: .top, spacing: 0) { if !docked { ProviderTopBar() } }
                        // As Gmail: a section's own page opens the sidebar from the screen's edge too. A page
                        // opened inside it covers this one, so there the same swipe goes back.
                        .gesture(SidebarEdgePull(edge: docked ? nil : side, moved: { distance in
                            pull = min(1, max(0, distance * out / Self.width))
                        }, ended: { distance, speed in
                            settle(opened: speed * out > 300 || (speed * out > -300 && distance * out > Self.width * 0.4))
                        }))
                        .onAppear { withAnimation(.smooth(duration: 0.2)) { _ = covered.remove(item) } }
                        .onDisappear { withAnimation(.smooth(duration: 0.2)) { _ = covered.insert(item) } }
                        // VoiceOver stays in the open menu. On the page: a NavigationStack ignores it.
                        .accessibilityHidden(open || !isActive)
                }
                .opacity(isActive ? 1 : 0)
                .allowsHitTesting(isActive)
                .accessibilityHidden(!isActive)
                .zIndex(isActive ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity)
        .environment(\.menuStripEdge, strip)
        .environment(\.menuStripWidth, stripWidth)
        .environment(\.openSidebar, OpenSidebarAction(action: docked || strip != nil ? nil : { settle(opened: true) }))
    }

    @ViewBuilder
    private var drawer: some View {
        Color.black.opacity(0.1)
            .background(.ultraThinMaterial.opacity(0.4))
            .ignoresSafeArea()
            .opacity(shown)
            .onTapGesture { close() }
            .gesture(closingDrag)
            .allowsHitTesting(open)
            .accessibilityHidden(true)
        SidebarPanel(selection: section, choose: pick)
            .frame(width: Self.width)
            .frame(maxHeight: .infinity)
            .background(Theme.sidebarBackground.ignoresSafeArea())
            .overlay(alignment: side == .leading ? .trailing : .leading) { Rectangle().fill(Theme.borderSoft).frame(width: 1).ignoresSafeArea() }
            .shadow(color: Theme.navy.opacity(shown > 0 ? 0.14 : 0), radius: 24, x: 8 * out)
            // Past the strip beside it too, where there is one.
            .offset(x: (shown - 1) * (Self.width + 132) * out)
            .gesture(closingDrag)
            .allowsHitTesting(open)
            // A container: a trait or an action put on it bare would go to each of its rows.
            .accessibilityElement(children: .contain)
            .accessibilityAction(.escape) { close() }
            .accessibilityHidden(!open)
    }

    private func pick(_ chosen: ProviderSection) {
        close()
        choose(chosen)
    }

    /// Open, a drag back to its side takes the sidebar with the finger; let go, it goes the rest of the way.
    /// Only a sideways drag: an up-and-down one scrolls the pages, and a row under the finger isn't tapped.
    private var closingDrag: SidebarClosingPull {
        SidebarClosingPull(out: out, moved: { distance in
            guard open else { return }
            pull = max(0, 1 + min(0, distance * out) / Self.width)
        }, ended: { distance, speed in
            guard open else { return }
            settle(opened: !(speed * out < -300 || (speed * out < 300 && distance * out < -Self.width * 0.4)))
        })
    }

    private func settle(opened: Bool) {
        withAnimation(reduceMotion ? nil : .timingCurve(0.22, 1, 0.36, 1, duration: 0.3)) {
            open = opened
            pull = nil
        }
    }

    private func close() { settle(opened: false) }

    private func fold() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { collapsed.toggle() }
    }
}

/// The sidebar beside the page, whole or as a rail of icons, remembered on this device. Its own
/// layout, not a split view: a split view hides its sidebar where there is little room (an iPad
/// upright), and it has no rail to be.
private struct DockedSidebar: View {
    let selection: ProviderSection
    let choose: (ProviderSection) -> Void
    let collapsed: Bool
    let toggle: () -> Void

    private var shape: some InsettableShape { RoundedRectangle(cornerRadius: 26, style: .continuous) }

    var body: some View {
        SidebarPanel(selection: selection, choose: choose)
            .frame(width: collapsed ? 72 : 256)
            .frame(maxHeight: .infinity)
            .background(Theme.sidebarBackground)
            .clipShape(shape)
            .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .shadow(color: Theme.navy.opacity(0.08), radius: 14, x: 2, y: 4)
            .padding(8)
            .environment(\.sidebarRail, SidebarRail(collapsed: collapsed, toggle: toggle))
            .accessibilityElement(children: .contain)
    }
}

/// A drag back to the menu's side that starts sideways (a pan that gives up when the finger first goes up, down or the other way).
private struct SidebarClosingPull: UIGestureRecognizerRepresentable {
    /// 1 for a menu on the left (closed by a drag to the left), -1 for one on the right.
    let out: CGFloat
    let moved: (CGFloat) -> Void
    let ended: (CGFloat, CGFloat) -> Void

    final class Sideways: UIPanGestureRecognizer {
        var out: CGFloat = 1
        private var start: CGPoint?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            super.touchesBegan(touches, with: event)
            if start == nil { start = touches.first?.location(in: nil) }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            if state == .possible, let start, let now = touches.first?.location(in: nil) {
                let dx = now.x - start.x, dy = now.y - start.y
                if hypot(dx, dy) > 4, abs(dy) > abs(dx) || dx * out > 0 { state = .failed; return }
            }
            super.touchesMoved(touches, with: event)
        }

        override func reset() {
            super.reset()
            start = nil
        }
    }

    func makeUIGestureRecognizer(context: Context) -> Sideways { Sideways() }

    func updateUIGestureRecognizer(_ recognizer: Sideways, context: Context) { recognizer.out = out }

    func handleUIGestureRecognizerAction(_ recognizer: Sideways, context: Context) {
        let distance = recognizer.translation(in: nil).x
        switch recognizer.state {
        case .began, .changed: moved(distance)
        case .ended: ended(distance, recognizer.velocity(in: nil).x)
        case .cancelled, .failed: ended(0, 1000 * out)
        default: break
        }
    }
}

/// A swipe in from the screen's edge on the menu's side (UIKit's edge pan: it never takes a touch that starts
/// elsewhere, so the page's taps and scrolling stay as they are). Reports how far the finger has come.
private struct SidebarEdgePull: UIGestureRecognizerRepresentable {
    /// The menu's side; nil where it is docked and there is nothing to pull.
    let edge: HorizontalEdge?
    let moved: (CGFloat) -> Void
    /// How far, and how fast it was going (points a second) when let go.
    let ended: (CGFloat, CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIScreenEdgePanGestureRecognizer {
        let recognizer = UIScreenEdgePanGestureRecognizer()
        updateUIGestureRecognizer(recognizer, context: context)
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        recognizer.isEnabled = edge != nil
        recognizer.edges = edge == .trailing ? .right : .left
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIScreenEdgePanGestureRecognizer, context: Context) {
        let distance = recognizer.translation(in: nil).x
        switch recognizer.state {
        case .began, .changed: moved(distance)
        case .ended: ended(distance, recognizer.velocity(in: nil).x)
        case .cancelled, .failed: ended(0, edge == .trailing ? 1000 : -1000)
        default: break
        }
    }
}

/// The web's phone top bar (56 tall, white, a hairline under it): the
/// sidebar button, the wordmark, the place when there are several, the bell.
struct ProviderTopBar: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var badges: Badges
    @Environment(\.openSidebar) private var openSidebar

    var body: some View {
        HStack(spacing: 12) {
            if openSidebar.action != nil {
                IconCircleButton(systemImage: "panel-left", label: L("Menu"), tint: Theme.inkStrong) { openSidebar() }
            }
            Image("Wordmark").resizable().scaledToFit().frame(height: 26)
                .accessibilityLabel("PawMiaw")
            Spacer(minLength: 4)
            if workspace.multiLocation { PlacesSwitcherMenu() }
            SearchTopBarButton()
            if workspace.canAny(.notificationsAppointments, .notificationsProviderFollowups, .notificationsRecordsDocumentation, .notificationsBilling, .notificationsClientMessages, .notificationsClientFacingReminders) {
                RouteLink(ProviderRoute.section(.notifications)) {
                    IconCircleLabel(systemImage: "bell", edge: badges.unreadNotifications > 0 ? Theme.destructive : Theme.borderSoft, glyphSize: 20)
                        .overlay(alignment: .topTrailing) {
                            if badges.unreadNotifications > 0 {
                                CountBadge(count: badges.unreadNotifications, color: Theme.destructive, cap: 9)
                                    .overlay(Capsule().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
                                    .offset(x: 6, y: -6)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(badges.unreadNotifications > 0 ? "\(L("Notifications")), \(badges.unreadNotifications)" : L("Notifications"))
            }
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 56)
        // Not under the strip a closed folding phone has at its side.
        .background(Theme.surface, ignoresSafeAreaEdges: .top)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.borderSoft).frame(height: 1) }
    }
}

// MARK: - The sidebar

/// The web's sidebar (provider-shell.tsx): the business switcher, the pages in
/// three groups with their numbers, and the person at the foot.
struct SidebarPanel: View {
    let selection: ProviderSection?
    let choose: (ProviderSection) -> Void
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var badges: Badges
    @Environment(\.sidebarRail) private var rail

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                PlacesSwitcherMenu(onOpen: { destination in
                    switch destination {
                    case .settings: choose(.settings)
                    case .locations, .addLocation: choose(.locations)
                    case .relocate: choose(.relocate)
                    }
                }, sidebar: true)
                    .frame(maxWidth: .infinity, alignment: rail.collapsed ? .center : .leading)
                // One search field in both: folding the sidebar never closes what it opened.
                let row = rail.collapsed ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                row {
                    SearchSidebarField(choose: choose)
                    if rail.toggle != nil && workspace.canAny(.notificationsAppointments, .notificationsProviderFollowups, .notificationsRecordsDocumentation, .notificationsBilling, .notificationsClientMessages, .notificationsClientFacingReminders) {
                        Button { choose(.notifications) } label: {
                            Glyph("bell", size: 16)
                                .foregroundStyle(selection == .notifications ? Theme.sidebarActiveInk : Theme.inkStrong)
                                .frame(width: 36, height: 36)
                                .background(selection == .notifications ? Theme.sidebarActive : Theme.surface, in: Circle())
                                .overlay(Circle().strokeBorder(badges.unreadNotifications > 0 ? Theme.destructive : Theme.sidebarBorder, lineWidth: Theme.borderWidth))
                                .overlay(alignment: .topTrailing) {
                                    if badges.unreadNotifications > 0 {
                                        CountBadge(count: badges.unreadNotifications, color: Theme.destructive, cap: 9)
                                            .overlay(Capsule().strokeBorder(Theme.sidebarBackground, lineWidth: Theme.borderWidth))
                                            .offset(x: 5, y: -5)
                                    }
                                }
                                .padding(4)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(L("Notifications"))
                        .accessibilityLabel(badges.unreadNotifications > 0 ? "\(L("Notifications")), \(badges.unreadNotifications)" : L("Notifications"))
                    }
                    SidebarRailButton()
                }
            }
            .padding(rail.collapsed ? 8 : 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.sidebarBorder).frame(height: 1) }
            ScrollViewReader { scroller in ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    let groups = SectionGroup.allCases.map { group in
                        (group, group.sections.filter { $0.isVisible(in: workspace, olfatoShown: badges.olfatoShown, pharmacyShown: badges.pharmacyShown) })
                    }.filter { !$0.1.isEmpty }
                    ForEach(Array(groups.enumerated()), id: \.offset) { index, entry in
                        if index > 0 { Rectangle().fill(Theme.sidebarBorder).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 8) }
                        if !rail.collapsed {
                            Text(entry.0.title.uppercased())
                                .font(Theme.text(10.9, weight: .heavy))
                                .tracking(1.75)
                                .foregroundStyle(Theme.inkSoft)
                                .lineLimit(1)
                                .frame(minHeight: 32)
                                .padding(.horizontal, 12)
                        }
                        VStack(spacing: 4) {
                            ForEach(entry.1) { section in
                                SidebarItem(section: section, count: badges.count(section), selected: section == selection) { choose(section) }.id(section)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 12)
            }
            // The page it is on is in sight, however short the screen.
            .onAppear { if let selection { scroller.scrollTo(selection) } } }
            SidebarAccountRow(choose: choose)
                .padding(rail.collapsed ? 8 : 12)
                .overlay(alignment: .top) { Rectangle().fill(Theme.sidebarBorder).frame(height: 1) }
        }
    }
}

/// One page in the sidebar: 32 tall, icon 16, label 14; chosen = PAW Blue
/// with a gold edge and white bold words; its number in a red capsule.
struct SidebarItem: View {
    let section: ProviderSection
    let count: Int
    let selected: Bool
    let action: () -> Void
    @Environment(\.sidebarRail) private var rail

    var body: some View {
        Button(action: action) {
            Group {
                if rail.collapsed {
                    SectionIcon(section: section, size: 20)
                        .frame(maxWidth: .infinity)
                        // No room beside the name: the number sits on the icon's corner.
                        .overlay {
                            CountBadge(count: count)
                                .overlay { if count > 0 { Capsule().strokeBorder(rail.onStrip ? Theme.menuStrip : Theme.sidebarBackground, lineWidth: Theme.borderWidth) } }
                                .scaleEffect(0.85)
                                .offset(x: 15, y: -12)
                        }
                } else {
                    HStack(spacing: 8) {
                        SectionIcon(section: section, size: 16)
                        Text(section.title).font(Theme.text(14, weight: selected ? .bold : .regular)).lineLimit(1)
                        Spacer(minLength: 4)
                        CountBadge(count: count)
                    }
                    .padding(.horizontal, 12)
                }
            }
            .foregroundStyle(selected ? Theme.sidebarActiveInk : rail.onStrip ? Theme.inkStrong : Theme.inkSoft)
            .frame(minHeight: 44)
            .background {
                if selected {
                    Capsule().fill(Theme.sidebarActive)
                    Capsule().strokeBorder(Theme.sidebarActiveBorder, lineWidth: Theme.borderWidth)
                }
            }
            .shadow(color: selected ? Theme.blueFixed.opacity(0.14) : .clear, radius: 11, y: 10)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // Its name under the pointer, as on the web.
        .help(section.title)
        .accessibilityLabel(count > 0 ? "\(section.title), \(count > 99 ? "99+" : String(count))" : section.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Folds the docked sidebar into its icons and back (web `SidebarTrigger`; ⌘B).
private struct SidebarRailButton: View {
    @Environment(\.sidebarRail) private var rail

    var body: some View {
        if let toggle = rail.toggle {
            Button(action: toggle) {
                Glyph("panel-left", size: 16)
                    .foregroundStyle(Theme.inkStrong)
                    .frame(width: 36, height: 36)
                    .background(Theme.surface, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
                    .padding(-4)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("b", modifiers: .command)
            .help(label)
            .accessibilityLabel(label)
        }
    }

    private var label: String { rail.collapsed ? L("Expand the menu") : L("Collapse the menu") }
}

/// A section's icon: the web's Lucide icon (Olfato AI wears its corgi).
struct SectionIcon: View {
    let section: ProviderSection
    var size: CGFloat = 16

    var body: some View {
        if section == .olfato {
            Image("OlfatoFace").resizable().scaledToFit().frame(width: size + 2, height: size + 2)
        } else {
            Glyph(section.icon, size: size)
        }
    }
}

/// The person at the foot of the sidebar, opening the account menu.
private struct SidebarAccountRow: View {
    let choose: (ProviderSection) -> Void
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var localization: LocalizationManager
    @AppStorage("pawmiaw.negocios.theme") private var theme = "light"
    @Environment(\.sidebarRail) private var rail
    @State private var confirmSignOut = false

    var body: some View {
        Menu {
            if let user = session.user {
                Section(user.email) {
                    Button { choose(.accountSecurity) } label: { GlyphLabel(L("Your account"), icon: "user-round") }
                    Button { choose(.workspaceInvitations) } label: { GlyphLabel(L("Business invitations"), icon: "mail") }
                    Button { choose(.notificationSettings) } label: { GlyphLabel(L("Notification settings"), icon: "bell-ring") }
                }
            }
            Picker(selection: Binding(get: { theme }, set: { theme = $0 })) {
                Text(L("Light")).tag("light")
                Text(L("Dark")).tag("dark")
            } label: { GlyphLabel(L("Theme"), icon: theme == "dark" ? "moon" : "sun") }
            .pickerStyle(.menu)
            Picker(selection: Binding(get: { localization.currentLanguage }, set: { localization.setLanguage($0) })) {
                ForEach(AppLanguage.allCases) { Text($0.displayName).tag($0) }
            } label: { GlyphLabel(L("Language"), icon: "languages") }
            .pickerStyle(.menu)
            Button(role: .destructive) { confirmSignOut = true } label: { GlyphLabel(L("Sign out"), icon: "log-out") }
        } label: {
            HStack(spacing: 8) {
                AccountAvatar(name: session.user?.name, imageURL: session.user?.image, size: 28)
                if !rail.collapsed {
                    Text(session.user?.name.split(separator: " ").first.map(String.init) ?? "")
                        .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, rail.collapsed ? 4 : 10)
            .padding(.vertical, 8)
            .background(Theme.sidebarControl, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.sidebarControlBorder, lineWidth: Theme.borderWidth))
        }
        .accessibilityLabel([session.user?.name, L("Your account")].compactMap { $0?.nonEmpty }.joined(separator: ", "))
        .confirmationDialog(L("Sign out of PawMiaw Business?"), isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button(L("Sign out"), role: .destructive) { Task { await session.signOut() } }
        }
    }
}

/// The account's face: the photo, or white initials on PAW Blue.
struct AccountAvatar: View {
    let name: String?
    var imageURL: String? = nil
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(Theme.blueFixed)
            Text(NameText.initials(name)).font(Theme.text(size * 0.36, weight: .bold)).foregroundStyle(.white)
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

/// The business's mark: its logo on white, or its initials on PAW Blue.
struct BusinessMarkView: View {
    let name: String
    var logoURL: String? = nil
    var size: CGFloat = 40

    var body: some View {
        ZStack {
            if let url = APIConfig.assetURL(logoURL) {
                Circle().fill(.white)
                AsyncImage(url: url) { phase in
                    if let image = phase.image { image.resizable().scaledToFit() }
                }
                .padding(2)
                .clipShape(Circle())
            } else {
                Circle().fill(Theme.blueFixed)
                Text(NameText.initials(name)).font(Theme.text(12, weight: .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(Theme.borderSoft, lineWidth: logoURL == nil ? 0 : Theme.borderWidth))
    }
}

/// The place this device works at, on a page's toolbar: the business's one
/// switcher (`PlacesSwitcherMenu`), shown when there is more than one place
/// and the docked iPad sidebar is in use (phones already show it in `ProviderTopBar`).
struct LocationMenu: View {
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        if sizeClass == .regular && workspace.multiLocation {
            PlacesSwitcherMenu()
        }
    }
}

// MARK: - Page bar

extension View {
    /// A page's bar. Root sections hide the system bar and keep the wordmark (`ProviderTopBar`). An
    /// opened page's bar says what is open (the owner, 29 Dec 2026): on a phone its `ModuleHeader` puts
    /// its photo, name, line and round buttons there; on an iPad the wordmark, and its photo and name
    /// once the header is scrolled past. Until there is a header (loading, an error), a phone's bar has the page's title.
    func providerPage(_ title: String, root: Bool = false) -> some View {
        modifier(ProviderPageBar(title: title, root: root))
    }
}

private extension View {
    /// What scrolls under a bar with a name in it goes under the page's own ground: iOS's edge lets it
    /// show through the name, and beside a closed fold's strip it covers the strip's colour too. The bar
    /// stays while scrolling (iOS 27 hides it on a closed fold).
    @ViewBuilder func groundUnderBar(_ on: Bool) -> some View {
        let page = overlay(alignment: .top) {
            if on {
                LinearGradient(colors: [Theme.canvas, Theme.canvas.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 10)
                    .background(alignment: .top) { Theme.canvas.frame(height: 0).background(Theme.canvas.ignoresSafeArea(edges: .top)) }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        if #available(iOS 27.0, *) {
            page.scrollEdgeEffectHidden(on, for: .top).toolbarMinimizationBehavior(on ? .never : .automatic, for: .navigationBar)
        } else if #available(iOS 26.0, *) {
            page.scrollEdgeEffectHidden(on, for: .top)
        } else {
            page
        }
    }
}

private struct ProviderPageBar: ViewModifier {
    let title: String
    let root: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.isPresented) private var isPresented
    @State private var headerInBar = false
    /// The page in the window, under the bar.
    @State private var page = CGRect.zero

    func body(content: Content) -> some View {
        content
            .environment(\.pageBar, isPresented ? PageBar(phone: sizeClass != .regular, bottom: page.minY, width: page.width) : nil)
            .onPreferenceChange(HeaderInBar.self) { headerInBar = $0 }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page = $0 }
            .groundUnderBar(isPresented)
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if sizeClass != .regular, isPresented {
                    if !headerInBar {
                        ToolbarItem(placement: .principal) {
                            Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                                .lineLimit(1)
                                .frame(idealWidth: page.width, maxWidth: .infinity, alignment: .leading)
                                .accessibilityAddTraits(.isHeader)
                        }
                    }
                } else if sizeClass != .regular {
                    ToolbarItem(placement: .principal) {
                        Image("Wordmark")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 26)
                            .accessibilityLabel(title.nonEmpty ?? "PawMiaw")
                            .accessibilityAddTraits(.isHeader)
                    }
                } else if isPresented, !headerInBar {
                    ToolbarItem(placement: .principal) {
                        BarWordmark().frame(idealWidth: page.width, maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .background(PageGround())
    }
}

extension ProviderSection {
    /// Home, or in a DEBUG build the page named by `PAWMIAW_DEBUG_SECTION` (a design review opens a page directly).
    static var launchSection: ProviderSection {
        #if DEBUG
        if let name = ProcessInfo.processInfo.environment["PAWMIAW_DEBUG_SECTION"], let section = ProviderSection(rawValue: name) { return section }
        #endif
        return .home
    }
}
