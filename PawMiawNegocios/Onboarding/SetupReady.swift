//
//  SetupReady.swift
//  PawMiawNegocios
//
//  After setup's last save: "Veterinaria Sol is ready!" and the one choice left, try
//  Business for the free days or stay on Free. With nothing to choose (a plan already
//  paid, free days used and no store, someone who doesn't manage the plan) it is a few
//  things that help on day one, each opening the workspace right at that place. The gate opens the workspace once it is read again, so it is read
//  here and not when setup ends.
//

import SwiftUI

/// Where the workspace opens after setup: taken once by the screen it names.
@MainActor
enum SetupArrival {
    enum Place { case client, team, prices, stayPrices, visit }
    private static var place: Place?

    static func open(_ next: Place?) { place = next }

    /// The section the workspace opens on, when something was asked for.
    static var section: ProviderSection? {
        switch place {
        case .client: .clients
        case .team: .staff
        case .prices, .visit: .home
        case .stayPrices: .stays
        case nil: nil
        }
    }

    /// True for the screen that shows what was asked, and only once.
    static func take(_ asked: Place) -> Bool {
        guard place == asked else { return false }
        place = nil
        return true
    }
}

extension OnboardSetupModel {
    /// Something ticked has no price yet.
    var hasUnpriced: Bool { state?.offeredServices.contains { ($0.priceAmount ?? 0) <= 0 } ?? false }
    /// A hotel or a daycare and nothing else: its prices are its rooms’, in Stays.
    var staysOnly: Bool {
        let kinds = state?.business?.enabledCategories ?? []
        return !kinds.isEmpty && kinds.allSatisfy(Self.stayOnly.contains)
    }
}

struct OnboardReadyPage: View {
    let workspace: ProviderWorkspace
    let name: String
    let unpriced: Bool
    let staysOnly: Bool
    @EnvironmentObject private var store: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// Which of the ways in is opening.
    @State private var opening: String?
    @State private var offer: PlanOffer?
    /// The offer was asked for (read or not): what the page is about is known.
    @State private var asked = false
    @State private var tries = true
    @State private var starting = false
    @State private var showsPlans = false
    @State private var done: PlanDonePage.Kind?

    /// The owner of a business on Free with something to try or to buy; anyone else goes straight to work.
    private var chooses: Bool {
        guard WorkspaceAccess.managesPlan(workspace), WorkspaceAccess.phase(workspace) == "free", let offer else { return false }
        return offer.trial.eligible || offer.payments.appStore != nil
    }

    var body: some View {
        Group {
            if let done {
                PlanDonePage(kind: done, doneTitle: L("Go to Home"), isWorking: opening == "home", linkTitle: L("Invite your team"), onLink: { open(.team, "team") }) { open(nil, "home") }
            } else if !asked {
                LoadingState().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface.ignoresSafeArea())
            } else if chooses {
                choice
            } else {
                dayOne
            }
        }
        .environment(\.modalAsPage, true)
        .task {
            if WorkspaceAccess.managesPlan(workspace) { offer = try? await PlanOffer.read() }
            asked = true
        }
        .sheet(isPresented: $showsPlans) {
            OnboardPlansScreen(workspace: workspace, picks: PlanCatalog.featuredKey, doneTitle: L("Go to Home"), onInvite: { showsPlans = false; open(.team, "team") }) { changed in
                showsPlans = false
                if changed { open(nil, "home") }
            }
            .presentationSizing(.page)
        }
    }

    // MARK: Try Business, or stay on Free

    private var choice: some View {
        let business = PlanCatalog.plans.first { $0.key == PlanCatalog.featuredKey } ?? PlanCatalog.plans[0]
        let trial = offer?.trial.eligible == true ? offer?.trial : nil
        return PlanHeroPage(art: .crew, hue: .sky, title: LF("%@ is ready!", name), message: L("How do you want to start?"),
                            primaryTitle: !tries ? L("Start on Free") : trial.map { LF("Start %d days free", $0.days) } ?? L("See the plans"),
                            isWorking: starting || opening == "home",
                            linkTitle: L("See all plans"), onLink: { showsPlans = true },
                            onPrimary: { tries ? start(business) : open(nil, "home") }) {
            FilledGrid(minimum: 320, fills: true) {
                PlanTile(icon: business.icon, hue: business.hue, title: trial == nil ? business.name : LF("Try %@", business.name),
                         lead: trial.map { LF("%d days free", $0.days) }, detail: trial == nil ? L(business.summary) : L("no card"),
                         price: trial == nil ? PlanCatalog.usd(business.monthly) : nil, unit: trial == nil ? L("a month@price") : nil,
                         highlights: [LF("Up to %d people", business.seats), LP(business.locations, "%d location", "%d locations"), L("Olfato AI and your own brand")], on: tries) { tries = true }
                PlanTile(icon: "store", hue: .butter, title: L("Stay on Free"), detail: L(PlanCatalog.freePlan.summary), price: PlanCatalog.usd(0),
                         highlights: PlanCatalog.freePlan.highlights.map { L($0) }, on: !tries, open: sizeClass == .regular) { tries = false }
            }
            .disabled(starting || opening != nil)
        }
    }

    private func start(_ plan: PlanCatalogEntry) {
        guard let trial = offer?.trial, trial.eligible else { showsPlans = true; return }
        starting = true
        Task {
            defer { starting = false }
            do {
                // The workspace is read again only on the way in: reading it here would open it over this page.
                let started = try await PlanOffer.startTrial(plan: plan.plan)
                withAnimation { done = .trial(plan: plan.plan, ends: DateText.parse(started.trialEndsAt), days: trial.days) }
            } catch is CancellationError {} catch {
                Toast.error(error)
                if let read = try? await PlanOffer.read() { offer = read }
            }
        }
    }

    // MARK: Nothing to choose: straight to work

    private var dayOne: some View {
        PlanHeroPage(art: .crew, hue: .sky, title: LF("%@ is ready!", name), message: L("Things that help on day one:"),
                     primaryTitle: L("Go to Home"), isWorking: opening == "home", onPrimary: { open(nil, "home") }) {
            FilledGrid(minimum: 260, fills: true) {
                tile("client", .client, L("Add your first client"), "user-plus", .sky)
                if WorkspaceAccess.phase(workspace) != "free" { tile("team", .team, L("Invite your team"), "users-round", .lavender) }
                if staysOnly {
                    tile("stayPrices", .stayPrices, L("Set your stay prices"), "badge-dollar-sign", .peach)
                } else if unpriced {
                    tile("prices", .prices, L("Set your prices"), "badge-dollar-sign", .peach)
                } else {
                    tile("visit", .visit, L("Book a visit"), "calendar-plus", .butter)
                }
            }
        }
    }

    private func tile(_ id: String, _ place: SetupArrival.Place, _ title: String, _ icon: String, _ hue: Hue) -> some View {
        OnboardTile(title: title, icon: icon, hue: hue, isWorking: opening == id) { open(place, id) }.disabled(opening != nil)
    }

    private func open(_ place: SetupArrival.Place?, _ id: String) {
        opening = id
        SetupArrival.open(place)
        Task {
            await store.refresh()
            announceDataChanged()
            // Not read (no signal): still here, and it can be pressed again.
            if store.current?.setupCompletedAt == nil { Toast.error(L("We couldn’t open your business. Try again.")) }
            opening = nil
        }
    }
}

/// A big way in: its mark, what it does and an arrow.
struct OnboardTile: View {
    let title: String
    var detail: String? = nil
    let icon: String
    let hue: Hue
    var isWorking = false
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                FormMark(icon, hue: hue, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    if let detail { Text(detail).font(Theme.text(14)).foregroundStyle(Theme.inkSoft) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isWorking { ProgressView().controlSize(.small) } else { Glyph("chevron-right", size: 18).foregroundStyle(Theme.inkSoft) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: .infinity, alignment: .leading)
            .background(Theme.surface, in: shape)
            .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}
