//
//  PlanPages.swift
//  PawMiawNegocios
//
//  The look every page about the plan shares (the ready page, "Bring your team in",
//  Olfato AI, "Your 7 days started", "You are on Free now"): the PawMiaw corgis on one
//  of the app's colours, a title, one line, and the choice under it. On a phone the
//  picture is on top; where there is room (an iPad, an open folding phone) it takes
//  the left side and the choice the right.
//

import SwiftUI

/// The picture of a plan page.
enum PlanArt: String {
    /// The vet, the groomer and the walker: a team.
    case crew = "PlanCrew"
    /// Something good happened.
    case party = "PlanParty"
    /// Olfato AI.
    case vet = "PlanVet"
}

struct PlanHeroPage<Content: View>: View {
    let art: PlanArt
    var hue: Hue = .sky
    let title: String
    var message: String? = nil
    var primaryTitle: String? = nil
    var isWorking = false
    /// Why it can't go on, said where the button would be.
    var primaryHint: String? = nil
    /// One small line over the button.
    var note: String? = nil
    /// The quiet way on, under the button ("Not now", "See all plans").
    var linkTitle: String? = nil
    var onLink: (() -> Void)? = nil
    var onPrimary: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content

    @Environment(\.modalAsPage) private var asPage

    /// Side by side where it is wider than tall; a tablet held upright keeps the picture on top, bigger.
    private func wide(_ size: CGSize) -> Bool { size.width >= 640 && size.width > size.height * 0.95 }
    /// A short screen gives the picture less.
    private func artHeight(_ size: CGSize) -> CGFloat { size.width >= 640 ? min(380, size.height * 0.32) : min(200, max(110, size.height * 0.24)) }

    var body: some View {
        // The room comes from the container and never from what is laid out in it: a size measured off
        // the page and stored sent an unfolding iPhone Duo into a layout loop that never ended.
        GeometryReader { room in
            Group {
                if wide(room.size) { sideBySide(room.size) } else { stacked(room.size) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        // The footer runs to the bottom edge, as every drawer's (ProviderModal).
        .ignoresSafeArea(.container, edges: .bottom)
        .background(Theme.surface.ignoresSafeArea())
        .environment(\.menuStripEdge, nil)
        .toolbar(.hidden, for: .navigationBar)
        .interactiveDismissDisabled(isWorking)
        .presentationDragIndicator(asPage ? .hidden : .visible)
        .presentationCornerRadius(Theme.cardRadius)
        .presentationBackground(Theme.surface)
    }

    private var ground: some ShapeStyle { Theme.wash(hue.color, 32) }

    private func stacked(_ size: CGSize) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    picture.frame(maxWidth: .infinity).frame(height: artHeight(size)).padding(.top, size.width >= 640 ? 32 : asPage ? 12 : 28).padding(.horizontal, 20)
                        .background { Rectangle().fill(ground).ignoresSafeArea(edges: .horizontal) }
                    VStack(alignment: .leading, spacing: 16) {
                        words(size)
                        content()
                    }
                    .environment(\.modalAsPage, false)
                    .padding(.horizontal, 20).padding(.vertical, 20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background { Rectangle().fill(Theme.surface).ignoresSafeArea(edges: .horizontal) }
                }
            }
            // On an iPhone Duo it also runs under the clock's strip at the side.
            .scrollClipDisabled()
            // The picture's colour runs up behind the status bar, also while pulled down.
            .background(alignment: .top) { Rectangle().fill(ground).frame(height: artHeight(size) + 40).ignoresSafeArea(edges: [.top, .horizontal]) }
            footer(size)
        }
    }

    private func sideBySide(_ size: CGSize) -> some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 20) {
                words(size)
                Spacer(minLength: 0)
                picture.frame(maxWidth: .infinity, maxHeight: max(200, size.height * 0.5), alignment: .bottom)
            }
            .padding(.horizontal, 24).padding(.top, 40)
            .frame(width: size.width * 0.38)
            .frame(maxHeight: .infinity)
            .background { Rectangle().fill(ground).ignoresSafeArea() }
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) { content() }
                        .environment(\.modalAsPage, false)
                        .padding(.horizontal, 24).padding(.top, 36).padding(.bottom, 20)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                footer(size)
            }
        }
    }

    private var picture: some View {
        Image(art.rawValue).resizable().scaledToFit().accessibilityHidden(true)
            // Standing on the edge of its colour.
            .frame(maxHeight: .infinity, alignment: .bottom)
    }

    private func words(_ size: CGSize) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.brandHeading(size.width >= 640 ? 32 : 26, relativeTo: .title)).tracking(-0.2).foregroundStyle(Theme.inkStrong)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message).font(Theme.text(16)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func footer(_ size: CGSize) -> some View {
        if primaryTitle != nil || primaryHint != nil || linkTitle != nil {
            VStack(spacing: 6) {
                if let note {
                    Text(note).font(Theme.text(13)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity).padding(.bottom, 2)
                }
                if let primaryHint {
                    Text(primaryHint).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, minHeight: 44)
                } else if let primaryTitle, let onPrimary {
                    PMButton(primaryTitle, size: .sheet, fullWidth: true, isWorking: isWorking, action: onPrimary)
                }
                if let linkTitle, let onLink {
                    PMButton(linkTitle, variant: .ghost, size: .modal, fullWidth: true, tint: Theme.blueText, action: onLink).disabled(isWorking)
                }
            }
            .padding(.horizontal, wide(size) ? 24 : 20).padding(.top, 12).padding(.bottom, linkTitle == nil ? 24 : 16)
            .frame(maxWidth: .infinity)
            .background { Rectangle().fill(Theme.surface).ignoresSafeArea(edges: .bottom) }
            .overlay(alignment: .top) { Rectangle().fill(Theme.borderSoft).frame(height: 1).ignoresSafeArea(edges: .horizontal) }
        }
    }
}

// MARK: - Pieces

/// One plan to pick: its mark, its name, what it holds, its price, and what it brings once picked.
struct PlanTile: View {
    let icon: String
    let hue: Hue
    let title: String
    /// Said in blue before the detail ("7 days free").
    var lead: String? = nil
    let detail: String
    var price: String? = nil
    var unit: String? = nil
    var badge: String? = nil
    var highlights: [String] = []
    let on: Bool
    /// Every tile says what it brings (a wide page), not only the one picked.
    var open = false
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        Button {
            withAnimation(.easeOut(duration: 0.2)) { action() }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    FormMark(icon, hue: hue, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                        (Text(lead ?? "").font(Theme.text(13, weight: .bold)).foregroundColor(Theme.blueText)
                            + Text((lead == nil ? "" : ", ") + detail).font(Theme.text(13, weight: .medium)).foregroundColor(Theme.inkSoft))
                        if let badge {
                            Text(badge).font(Theme.text(12, weight: .bold)).foregroundStyle(Hue.lavender.ink)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Theme.wash(Hue.lavender.color, 28), in: Capsule())
                                .padding(.top, 2)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if let price {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(price).font(.brandHeading(19, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                            if let unit { Text(unit).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.inkSoft) }
                        }
                        .fixedSize()
                    }
                    ChoiceTick(on: on)
                }
                if on || open, !highlights.isEmpty { PlanPoints(highlights) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity, alignment: .topLeading)
            .background(on ? AnyShapeStyle(Theme.wash(Hue.sky.color, 14)) : AnyShapeStyle(Theme.surface), in: shape)
            .overlay(shape.strokeBorder(on ? Theme.blue : Theme.borderSoft, lineWidth: on ? 2 : Theme.borderWidth))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// What a plan brings, a check before each.
struct PlanPoints: View {
    let points: [String]
    var size: CGFloat = 14
    init(_ points: [String], size: CGFloat = 14) { self.points = points; self.size = size }

    var body: some View {
        VStack(alignment: .leading, spacing: size > 14 ? 12 : 6) {
            ForEach(points, id: \.self) { point in
                HStack(alignment: .top, spacing: 8) {
                    Glyph("check", size: size + 1).foregroundStyle(Theme.blue).padding(.top, 2)
                    Text(point).font(Theme.text(size)).foregroundStyle(Theme.inkStrong)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One line of a plan page: a mark, what it is, and its detail; joined by a line when they follow one another in time.
struct PlanStep: View {
    let icon: String
    let hue: Hue
    let title: String
    let detail: String
    /// The line down to the next one.
    var continues = false

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            FormMark(icon, hue: hue, size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Text(detail).font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .padding(.bottom, continues ? 20 : 0)
        .background(alignment: .leading) {
            if continues { Capsule().fill(Theme.borderSoft).frame(width: 2).padding(.leading, 21).padding(.top, 46).padding(.bottom, 2) }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What just happened

/// The plan changed: what happens next, and the way on.
struct PlanDonePage: View {
    enum Kind: Equatable {
        /// The free days started, on this plan, until this day.
        case trial(plan: String, ends: Date?, days: Int)
        case bought(plan: String)
        case free(pausedPeople: Int, pausedLocations: Int)
    }

    let kind: Kind
    var doneTitle: String = L("Done")
    var isWorking = false
    var linkTitle: String? = nil
    var onLink: (() -> Void)? = nil
    let onDone: () -> Void

    var body: some View {
        PlanHeroPage(art: .party, hue: hue, title: title, message: message, primaryTitle: doneTitle, isWorking: isWorking,
                     linkTitle: linkTitle, onLink: onLink, onPrimary: onDone) {
            switch kind {
            case .trial(let plan, let ends, _): trial(plan, ends)
            case .bought(let plan): bought(plan)
            case .free(let people, let locations): free(people, locations)
            }
        }
    }

    private var hue: Hue { if case .trial = kind { .butter } else { .mint } }

    private var title: String {
        switch kind {
        case .trial(_, _, let days): LF("Your %d days started", days)
        case .bought(let plan): LF("You are on %@", WorkspaceAccess.planName(plan) ?? plan)
        case .free: L("You are on Free now")
        }
    }

    private var message: String {
        switch kind {
        case .trial: L("This is what happens next.")
        case .bought: L("Thank you! Everything is open.")
        case .free: L("Everything you made is here.")
        }
    }

    private func trial(_ plan: String, _ ends: Date?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            PlanStep(icon: "check", hue: .mint, title: L("Today"), detail: LF("Everything in %@ is open. No card.", WorkspaceAccess.planName(plan) ?? plan), continues: true)
            if let ends {
                PlanStep(icon: "bell", hue: .peach, title: WorkspaceAccess.day(ends.addingTimeInterval(-3 * 86_400)),
                         detail: L("We remind you by email and in the app."), continues: true)
            }
            PlanStep(icon: "store", hue: .sky, title: ends.map(WorkspaceAccess.day) ?? L("The last day"), detail: L("Choose a plan, or continue on Free."))
        }
        .padding(.top, 4)
    }

    private func bought(_ plan: String) -> some View {
        let entry = PlanCatalog.entry(plan: plan)
        return VStack(alignment: .leading, spacing: 16) {
            if let entry {
                PlanStep(icon: "users-round", hue: .lavender, title: LP(entry.seats, "%d person", "%d people"), detail: L("Invite them from Staff."))
                PlanStep(icon: "map-pin", hue: .mint, title: LP(entry.locations, "%d location", "%d locations"), detail: L("Add them from Locations."))
            }
            PlanStep(icon: "smartphone", hue: .sky, title: L("App Store"), detail: L("Change it or cancel it there, whenever you want."))
        }
        .padding(.top, 4)
    }

    @ViewBuilder private func free(_ people: Int, _ locations: Int) -> some View {
        PlanPoints([L("All your clients, pets and visits"), L("Your calendar and your payments"), L("No card and no end date")], size: 16)
        if people > 0 {
            paused("users-round", LP(people, "%d person is paused", "%d people are paused"))
        }
        if locations > 0 {
            paused("map-pin", LP(locations, "%d location is paused", "%d locations are paused"))
        }
    }

    private func paused(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 14) {
            IconBadge(icon: icon, accent: Theme.mango, size: 44, ink: .strong)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Text(L("They come back when you choose a plan.")).font(Theme.text(14)).foregroundStyle(Theme.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .background(Theme.wash(Theme.mango, 24), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
    }
}
