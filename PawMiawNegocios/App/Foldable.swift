//
//  Foldable.swift
//  PawMiawNegocios
//
//  What a folding phone (iPhone Duo) asks of the app. Closed, its screen is short and wide
//  and iOS keeps a strip at its side for the clock and the signal, instead of a bar on top:
//  the menu's icons go in that strip (`MenuStrip`). Open, it is as wide as a small iPad: the
//  app turns sideways there and uses the iPad's layouts. Every other iPhone stays upright.
//

import SwiftUI

extension EnvironmentValues {
    /// The side where iOS keeps its strip (a closed folding phone); nil on every other screen.
    /// Only the frame reads it: inside a page iOS answers nil.
    var systemStripEdge: HorizontalEdge? {
        if #available(iOS 27.1, *) { return toolbarVerticalEdge }
        return nil
    }

    /// The side of the menu's strip, for the pages: nil where there is none.
    @Entry var menuStripEdge: HorizontalEdge? = nil
    @Entry var menuStripWidth: CGFloat = 0
}

/// Which way the app may turn: an iPhone stays upright, unless it is a folding one. Told by the
/// screen's shape: every other iPhone is at least 1.7 times as tall as it is wide.
final class AppOrientation: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return .all }
        guard let size = window?.windowScene?.screen.bounds.size, min(size.width, size.height) > 0 else { return .portrait }
        return max(size.width, size.height) / min(size.width, size.height) < 1.7 ? .allButUpsideDown : .portrait
    }
}

/// A page's ground, and the strip's beside it (the sidebar's colour, from the clock to the foot).
/// It lies under iOS's own back button, so the strip can't draw it over the page.
struct PageGround: View {
    var color: Color = Theme.canvas
    @Environment(\.menuStripEdge) private var edge
    @Environment(\.menuStripWidth) private var width

    var body: some View {
        color
            .overlay(alignment: edge == .trailing ? .trailing : .leading) {
                if let edge { StripGround(edge: edge).frame(width: width) }
            }
            .ignoresSafeArea()
    }
}

private struct StripGround: View {
    let edge: HorizontalEdge

    var body: some View {
        Theme.menuStrip
            .overlay(alignment: edge == .trailing ? .leading : .trailing) { Rectangle().fill(Theme.menuStripEdge).frame(width: 1) }
    }
}

/// The menu's icons in the strip at the screen's side, under the clock: the whole menu's button and
/// every page, one tap away. It takes no room from the page.
struct MenuStrip: View {
    let edge: HorizontalEdge
    let selection: ProviderSection
    /// The whole menu is out: the first button puts it back.
    let open: Bool
    /// A page is opened over the section's own.
    let pushed: Bool
    let toggle: () -> Void
    let choose: (ProviderSection) -> Void
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var badges: Badges

    /// Where the clock and the signal end: iOS draws them there and tells no app how tall they are.
    private static let clockEnd: CGFloat = 164
    /// iOS's own back button, which it puts there on an opened page: the icons start under it.
    private static let backButton: CGFloat = 66
    /// The rounded glass takes this much of the strip's outer side: iOS centres the clock in the rest.
    private static let outer: CGFloat = 12

    private var groups: [[ProviderSection]] {
        SectionGroup.allCases
            .map { $0.sections.filter { $0.isVisible(in: workspace, olfatoShown: badges.olfatoShown, pharmacyShown: badges.pharmacyShown) } }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        GeometryReader { proxy in
            let room = edge == .trailing ? proxy.safeAreaInsets.trailing : proxy.safeAreaInsets.leading
            // Landscape has no room under the clock's end for more than a few icons, and they scroll.
            VStack(spacing: 6) {
                Button(action: toggle) {
                    Glyph(open ? "x" : "panel-left", size: 20)
                        .foregroundStyle(Theme.inkStrong)
                        .scaleEffect(x: edge == .trailing && !open ? -1 : 1)
                        .frame(width: 48, height: 48)
                        .background(Theme.surface, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.menuStripEdge, lineWidth: Theme.borderWidth))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(open ? L("Close the menu") : L("Menu"))
                ScrollViewReader { scroller in
                    ScrollView(showsIndicators: false) {
                        VStack(spacing: 4) {
                            ForEach(Array(groups.enumerated()), id: \.offset) { index, sections in
                                if index > 0 { Rectangle().fill(Theme.menuStripEdge).frame(width: 28, height: 1).padding(.vertical, 4) }
                                ForEach(sections) { section in
                                    SidebarItem(section: section, count: badges.count(section), selected: section == selection) { choose(section) }
                                        .frame(width: 56)
                                        .id(section)
                                }
                            }
                        }
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity)
                    }
                    // Fades where it goes on, so a cut icon reads as "there is more".
                    .mask { VStack(spacing: 0) {
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    } }
                    .onAppear { scroller.scrollTo(selection, anchor: .center) }
                    .onChange(of: selection) { _, next in withAnimation { scroller.scrollTo(next, anchor: .center) } }
                }
            }
            .environment(\.sidebarRail, SidebarRail(collapsed: true, onStrip: true))
            .padding(.top, max(0, Self.clockEnd + (pushed ? Self.backButton : 0) - proxy.safeAreaInsets.top))
            .frame(width: max(0, room - Self.outer), height: proxy.size.height + proxy.safeAreaInsets.bottom, alignment: .top)
            .frame(width: room, alignment: edge == .trailing ? .leading : .trailing)
            // Its ground again, over a row that scrolls past the page's side. Not over iOS's back button.
            .background {
                StripGround(edge: edge)
                    .padding(.top, pushed ? Self.clockEnd + Self.backButton - proxy.safeAreaInsets.top : -proxy.safeAreaInsets.top)
                    .allowsHitTesting(false)
            }
            .offset(x: edge == .trailing ? proxy.size.width : -room)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L("Menu"))
        }
    }
}
