//
//  PlansScreen.swift
//  PawMiawNegocios
//
//  All the plans, with one picked and one button. Someone who still has their free
//  days starts them on the plan picked (no card, no store: PlanOffer.startTrial);
//  anyone else sees that plan's paywall (PlanPaywall), or, with none published,
//  buys it from here (PlanPurchase). Free starts here, or moves
//  a business there (FreePlanSheet). What happened is said on its own page
//  (PlanDonePage) before the workspace is read again.
//
//  Shown in place of the workspace for a business that never had a plan, and as a
//  sheet from the ready page, the Subscription page, the plan's banners, the limits
//  and the paused screen.
//

import RevenueCat
import SwiftUI

struct OnboardPlansScreen: View {
    /// The business, or nil for one about to be opened.
    let workspace: ProviderWorkspace?
    /// The plan marked when it opens.
    var picks: String? = nil
    /// The last page's button; the ready page goes to Home.
    var doneTitle: String = L("Done")
    /// "Invite your team" on the last page (the ready page's).
    var onInvite: (() -> Void)? = nil
    /// Presented as a sheet: the way out, instead of the account's. `true` once a plan started.
    var onClose: ((_ changed: Bool) -> Void)? = nil

    @EnvironmentObject private var store: Workspace
    @Environment(\.openURL) private var openURL
    @State private var offer: PlanOffer?
    @State private var loadError: String?
    @State private var prices: [String: String] = [:]
    @State private var cycle: PlanCycle = .monthly
    /// How often the plan running is paid.
    @State private var paidCycle: PlanCycle?
    /// A plan's key, or "free".
    @State private var chosen = PlanCatalog.featuredKey
    @State private var working = false
    @State private var checking = false
    @State private var movingToFree = false
    @State private var leaving = false
    @State private var wide = false
    /// Paid, and not opened yet: "Check again".
    @State private var settling = false
    @State private var done: PlanDonePage.Kind?
    /// The plans' paywalls, by key. Empty until they are published.
    @State private var paywalls: [String: RevenueCat.Offering] = [:]
    @State private var paywall: PlanPaywall.Item?
    /// What the paywall's button asked for, done once it has closed.
    @State private var afterPaywall: (() -> Void)?

    private var offersTrial: Bool { offer?.trial.eligible ?? false }
    /// Only the owner or whoever manages billing buys the plan.
    private var canChoose: Bool { workspace.map(WorkspaceAccess.managesPlan) ?? true }
    private var isFree: Bool { chosen == "free" }
    private var plan: PlanCatalogEntry? { PlanCatalog.plans.first { $0.key == chosen } }
    private var phase: String? { workspace.map(WorkspaceAccess.phase) }
    /// A plan being paid: Free waits until it ends.
    private var pays: Bool { ["active", "payment_retrying", "cancel_pending"].contains(phase ?? "") }
    /// The month or the year is chosen on the paywall.
    private var choosesOnPaywall: Bool { !offersTrial && PlanCatalog.plans.allSatisfy { paywalls[$0.key] != nil } }
    private var onStripe: Bool { pays && workspace?.billingProvider == "stripe" }

    var body: some View {
        Group {
            if let done {
                PlanDonePage(kind: done, doneTitle: onClose == nil ? L("Continue") : doneTitle, isWorking: checking, linkTitle: onInvite == nil ? nil : L("Invite your team"), onLink: onInvite) { finish() }
            } else {
                plans
            }
        }
        .environment(\.modalAsPage, onClose == nil)
        .onboardLeave($leaving)
        .sheet(isPresented: $movingToFree) {
            if let workspace {
                WorkspaceFreePlanSheet(workspace: workspace, doneTitle: doneTitle) {
                    await store.load(showLoading: false)
                    onClose?(true)
                }
            }
        }
        .sheet(item: $paywall, onDismiss: {
            let next = afterPaywall
            afterPaywall = nil
            next?()
        }) { item in
            PlanPaywall(item: item) { cycle in
                let running = pays && workspace?.plan == item.plan.plan && paidCycle == cycle
                afterPaywall = { if running { Toast.show(L("This is your plan now.")) } else { buy(item.plan, cycle) } }
                paywall = nil
            } onRestore: {
                afterPaywall = { Task { await restore() } }
                paywall = nil
            } onClose: { paywall = nil }
                .presentationSizing(.page)
        }
        .task { await load() }
        // Swiped away on the last page: the plan already changed.
        .onDisappear { if done != nil { Task { await store.load(showLoading: false); announceDataChanged() } } }
    }

    private var plans: some View {
        ProviderModal(title: L("Choose your plan"), primaryTitle: buttonTitle, isWorking: working,
                      cancelTitle: onClose == nil ? L("Leave") : L("Cancel"),
                      primaryHint: hint, primaryNote: note,
                      onCancel: { if let onClose { onClose(false) } else { leaving = true } }, onPrimary: start) {
            if offer != nil {
                VStack(alignment: .leading, spacing: 16) {
                    if let line { OnboardLine(line) }
                    if settling {
                        NoticeCard(tone: .info, title: L("The App Store has your payment"), message: L("Your plan opens here in a moment."), icon: "smartphone", look: .banner,
                                   actionTitle: L("Check again"), actionVariant: .primary, isWorking: checking, action: { Task { await check() } })
                    }
                    if !choosesOnPaywall {
                        Segmented(options: [
                            .init(value: PlanCycle.monthly, title: L("Monthly")),
                            .init(value: PlanCycle.annual, title: L("Annual") + " · " + L("2 months free")),
                        ], selection: $cycle, look: .raised, label: L("Billing cycle"), fill: true)
                    }
                    FilledGrid(minimum: 300, fills: true) {
                        if !pays { freeTile }
                        ForEach(PlanCatalog.plans) { tile($0) }
                    }
                    .disabled(!canChoose || working)
                    StitchedDivider()
                    included
                    if !offersTrial, offer?.payments.appStore != nil { fineLinks }
                }
                .onGeometryChange(for: Bool.self) { $0.size.width >= 612 } action: { wide = $0 }
            } else if let loadError {
                ErrorState(message: loadError) { await load() }
            } else {
                LoadingState()
            }
        }
    }

    // MARK: Words

    private var line: String? {
        if offersTrial, let days = offer?.trial.days { return LF("%d days free on the one you pick. No card.", days) }
        if phase == "trial", let workspace, let end = WorkspaceAccess.until(workspace) { return LF("You are in your free days until %@.", WorkspaceAccess.day(end)) }
        if phase == "locked" { return L("Everything you had is saved.") }
        return nil
    }

    private var buttonTitle: String? {
        guard let offer else { return nil }
        if isFree { return workspace == nil ? L("Start on Free") : L("Continue on Free") }
        if offer.trial.eligible { return LF("Start %d days free", offer.trial.days) }
        return phase == "trial" && workspace?.plan == plan?.plan ? LF("Stay on %@", plan?.name ?? "") : LF("Choose %@", plan?.name ?? "")
    }

    /// Why the plan picked can't start here.
    private var hint: String? {
        guard let offer else { return nil }
        if !canChoose { return L("Only the owner, or whoever manages the plan, can change it.") }
        if isFree {
            if phase == "free" { return L("This is your plan now.") }
            return workspace == nil && !offer.free.available ? L("You already have a business on Free. Pick a plan for this one.") : nil
        }
        if offer.trial.eligible { return nil }
        if onStripe { return L("This business already pays for a plan, and it doesn’t change here.") }
        if pays, workspace?.billingProvider == "google_play" { return L("This plan was bought on Google Play. Change it there, on the Android phone that bought it.") }
        if pays, workspace?.plan == plan?.plan, paidCycle == plan?.sold(cycle), !choosesOnPaywall || plan?.monthlyOnly == true { return L("This is your plan now.") }
        return offer.payments.appStore == nil ? L("Plans can’t be bought in the app yet. We’re finishing it.") : nil
    }

    /// What the App Store asks every subscription to say before it is bought.
    private var note: String? {
        guard hint == nil, !isFree, !offersTrial, !choosesOnPaywall, let plan else { return nil }
        return LF("%@. It renews on its own until you cancel it in the App Store.", per(price(plan), plan.sold(cycle)))
    }

    private func price(_ plan: PlanCatalogEntry) -> String {
        offer?.product(plan.plan, plan.sold(cycle)).flatMap { prices[$0.appleProductId] } ?? PlanCatalog.usd(plan.price(plan.sold(cycle))) + " USD"
    }

    private func per(_ price: String, _ cycle: PlanCycle) -> String { cycle == .annual ? LF("%@ a year", price) : LF("%@ a month", price) }

    // MARK: The tiles

    private func tile(_ plan: PlanCatalogEntry) -> some View {
        let cycle = plan.sold(cycle)
        let shown = offer?.product(plan.plan, cycle).flatMap { prices[$0.appleProductId] } ?? PlanCatalog.usd(plan.price(cycle))
        return PlanTile(icon: plan.icon, hue: plan.hue, title: plan.name, detail: L(plan.summary) + (plan.sold(self.cycle) == self.cycle ? "" : " · " + L("Paid monthly")), price: shown, unit: cycle == .annual ? L("a year@price") : L("a month@price"),
                        badge: workspace?.plan == plan.plan && (pays || phase == "trial") ? (pays ? L("Your plan") : L("Your free days")) : nil,
                        highlights: plan.highlights.map { L($0) }, on: chosen == plan.key, open: wide) { chosen = plan.key }
    }

    private var freeTile: some View {
        PlanTile(icon: "store", hue: .butter, title: L("Free@plan"), detail: L(PlanCatalog.freePlan.summary), price: PlanCatalog.usd(0), unit: L("always@price"),
                 badge: phase == "free" ? L("Your plan") : nil, highlights: PlanCatalog.freePlan.highlights.map { L($0) }, on: isFree, open: wide) { chosen = "free" }
    }

    private var included: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Every plan has the whole workspace")).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
            FilledGrid(minimum: 230, spacing: 8) { ForEach(PlanCatalog.everyPlanIncludes, id: \.self) { PlanPoints([L($0)]) } }
        }
    }

    private var fineLinks: some View {
        FlowLayout(spacing: 18) {
            if workspace != nil {
                Button { Task { await restore() } } label: {
                    HStack(spacing: 8) {
                        Text(L("Restore purchases")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blueText)
                        if checking { ProgressView().controlSize(.small) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain).disabled(checking)
            }
            OnboardLink(title: L("Terms")) { openURL(URL(string: "https://www.pawmiaw.com/terms")!) }
            OnboardLink(title: L("Privacy")) { openURL(URL(string: "https://www.pawmiaw.com/privacy")!) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Starting

    private func load() async {
        if offer == nil {
            offer = PlanOffer.known(newWorkspace: workspace == nil)
            if let picks { chosen = picks }
            else if let key = PlanCatalog.entry(plan: workspace?.plan)?.key, phase != "locked" { chosen = key }
        }
        do {
            let read = try await PlanOffer.read(newWorkspace: workspace == nil)
            offer = read
            loadError = nil
            if pays, paidCycle == nil, let summary: CashBillingSummary = try? await API.get("/provider-subscriptions/summary"), let paid = summary.billingCycle.flatMap(PlanCycle.init) {
                paidCycle = paid
                cycle = paid
            }
            prices = await PlanPurchase.prices(read)
            if canChoose, !onStripe, !read.trial.eligible, let workspace {
                paywalls = await PlanPurchase.paywalls(read, organizationId: workspace.organizationId)
                if choosesOnPaywall { cycle = .monthly }
            }
        } catch is CancellationError {
        } catch { loadError = errorText(error) }
    }

    private func start() {
        guard let offer else { return }
        if isFree {
            if workspace != nil { movingToFree = true } else { run { try await startFree() } }
        } else if let plan {
            if offer.trial.eligible {
                run {
                    let started = try await PlanOffer.startTrial(plan: plan.plan, newWorkspace: workspace == nil)
                    withAnimation { done = .trial(plan: plan.plan, ends: DateText.parse(started.trialEndsAt), days: offer.trial.days) }
                }
            } else {
                if choosesOnPaywall, let offering = paywalls[plan.key] { paywall = .init(plan: plan, offering: offering) }
                else { buy(plan, cycle) }
            }
        }
    }

    private func buy(_ plan: PlanCatalogEntry, _ cycle: PlanCycle) {
        guard let offer else { return }
        run {
            switch try await PlanPurchase.buy(plan: plan.plan, cycle: plan.sold(cycle), offer: offer, newWorkspace: workspace == nil, atRenewal: waitsForRenewal(plan)) {
            case .bought where waitsForRenewal(plan):
                Toast.show(LF("Your plan changes to %@ on the next renewal.", plan.name))
                await store.load(showLoading: false)
                onClose?(true)
            case .bought: withAnimation { done = .bought(plan: plan.plan) }
            case .settling: settling = true
            case .waiting: Toast.show(L("Someone has to approve this purchase. Your plan opens as soon as they do."))
            case .cancelled: break
            }
        }
    }

    /// The App Store changes to a smaller plan, or to paying by the year, when the paid time ends.
    private func waitsForRenewal(_ plan: PlanCatalogEntry) -> Bool {
        guard pays, let now = PlanCatalog.entry(plan: workspace?.plan) else { return false }
        return plan.seats <= now.seats
    }

    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        Task {
            defer { working = false }
            do { try await action() } catch is CancellationError {} catch {
                Toast.error(error)
                // The free days or Free were used meanwhile: the page says what is left.
                if let read = try? await PlanOffer.read(newWorkspace: workspace == nil) { offer = read }
            }
        }
    }

    private func startFree() async throws {
        let _: EmptyResponse = try await API.post("/provider-subscriptions/free", body: ["newWorkspace": true])
        await store.load(showLoading: false)
        onClose?(true)
    }

    private func finish() {
        checking = true
        Task {
            await store.load(showLoading: false)
            announceDataChanged()
            checking = false
            done = nil
            onClose?(true)
        }
    }

    private func restore() async {
        guard let offer, let workspace else { return }
        checking = true
        defer { checking = false }
        do {
            if try await PlanPurchase.restore(offer, organizationId: workspace.organizationId) {
                await store.load(showLoading: false)
                Toast.show(L("Your plan is back"))
                onClose?(true)
            } else {
                Toast.show(L("This Apple ID has no plan for this business."))
            }
        } catch { Toast.error(error) }
    }

    /// Reads the purchase again: once it is in, the plan is open.
    private func check() async {
        checking = true
        defer { checking = false }
        do {
            if let plan, try await PlanPurchase.sync(plan.plan) { settling = false; withAnimation { done = .bought(plan: plan.plan) } }
            else { Toast.show(L("Not yet. Wait a moment and check again.")) }
        } catch { Toast.error(error) }
    }
}
