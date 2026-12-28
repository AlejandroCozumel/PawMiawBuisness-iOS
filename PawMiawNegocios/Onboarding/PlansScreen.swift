//
//  PlansScreen.swift
//  PawMiawNegocios
//
//  Pay first: the plans, in the app (web components/app/provider-activation-panel.tsx
//  with plans/provider-plan-cards.tsx). The Monthly / Annual switch, Starter,
//  Business and Clínica with what each includes, Enterprise as a quote, and what
//  every plan has. The trial line is for someone who never had a plan
//  (`access.hadPlan == false`). Choosing a plan goes through `PlanPurchase.start`,
//  which for now opens the web's checkout; coming back, "Check again" reads the
//  workspace again (the app also does on returning from the background).
//
//  Shown in place of the workspace for a business that never paid, and as a sheet
//  from the paused screen ("Choose a plan") and from "Create my business".
//

import SwiftUI

// TODO(free-plan): the Free plan's card (no price, no card, "1 user · 1 location · 1 GB", no
// Olfato AI) beside Starter, Business and Clínica, choosing it with `POST /provider-subscriptions/free`
// (`newWorkspace` for a first business). The web's plans page has it; this screen doesn't yet
// (PORTING.md, the plans row). Until then a paused business's owner moves to Free from the
// paused screen ("Continue on Free", WorkspaceFreePlanSheet).
struct OnboardPlansScreen: View {
    /// The business, or nil for someone who has none yet (the web's checkout makes it).
    let workspace: ProviderWorkspace?
    /// Presented as a sheet: the way out, instead of the account buttons.
    var onClose: (() -> Void)? = nil

    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.openURL) private var openURL
    @State private var cycle: PlanCycle = .monthly
    @State private var opened: PlanCatalogEntry?
    @State private var checking = false
    @State private var startingFree = false
    @State private var movingToFree = false

    /// Free days only for someone who never had a plan (the server says so in `access.hadPlan`).
    private var offersTrial: Bool {
        guard let workspace else { return true }
        if let hadPlan = workspace.access?.hadPlan { return !hadPlan }
        return workspace.billingProvider == nil
    }

    /// Only the owner or whoever manages billing buys the plan.
    private var canChoose: Bool { workspace.map(WorkspaceAccess.managesPlan) ?? true }

    var body: some View {
        PageScroll(maxWidth: 1180, refresh: { await check() }) {
            Image("Wordmark").resizable().scaledToFit().frame(height: 28).frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            intro
            if let opened { returnNotice(opened) }
            Segmented(options: [
                .init(value: PlanCycle.monthly, title: L("Monthly")),
                .init(value: PlanCycle.annual, title: L("Annual") + " · " + L("2 months free")),
            ], selection: $cycle, look: .raised, label: L("Billing cycle"), fill: true)
            if cycle == .annual {
                Text(L("Annual plans bill 10 months upfront.")).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)], spacing: 16) {
                freeCard
                ForEach(PlanCatalog.plans) { planCard($0) }
            }
            if !canChoose {
                Text(L("Your role can view this workspace, but only a billing manager can activate the subscription."))
                    .font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.inkSoft)
            }
            enterpriseCard
            includedCard
            footer
        }
    }

    // MARK: Parts

    private var intro: some View {
        VStack(alignment: .leading, spacing: 8) {
            if offersTrial {
                (Text(L("Start your")) + Text(" ") + Text(L("14-day free trial")).foregroundColor(Theme.blue))
                    .font(.brandHeading(30, relativeTo: .largeTitle)).foregroundStyle(Theme.inkStrong)
                Text(L("Pick a plan: the 14-day trial needs no card. Then set up your business details and hours."))
                    .font(Theme.text(16)).foregroundStyle(Theme.inkSoft)
                Text(L("14 days free · no card needed · cancel anytime"))
                    .font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blue)
            } else {
                Text(L("Choose a plan to reopen your workspace"))
                    .font(.brandHeading(30, relativeTo: .largeTitle)).foregroundStyle(Theme.inkStrong)
                Text(L("Your workspace and its data are saved. Choose a plan to open it again."))
                    .font(Theme.text(16)).foregroundStyle(Theme.inkSoft)
            }
            if let name = workspace?.name {
                Text(name).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            }
        }
    }

    private func returnNotice(_ plan: PlanCatalogEntry) -> some View {
        NoticeCard(tone: .info, title: LF("Finish %@ in Safari, then come back here.", plan.name),
                   message: L("Once you finish there, this business opens here on its own. If it doesn’t, check again."),
                   icon: "external-link", look: .banner, actionTitle: L("Check again"), actionVariant: .primary, isWorking: checking,
                   action: { Task { await check() } })
    }

    private func planCard(_ plan: PlanCatalogEntry) -> some View {
        let featured = plan.key == PlanCatalog.featuredKey
        return VStack(alignment: .leading, spacing: 12) {
            Text(L(plan.badge).uppercased())
                .font(.brandText(11, weight: .heavy)).tracking(11 * 0.12).foregroundStyle(Theme.inkStrong)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(plan.accent, in: Capsule())
            VStack(alignment: .leading, spacing: 6) {
                Text(plan.name).font(.brandHeading(28, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
                Text(L(plan.summary)).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blue)
                Text(L(plan.description)).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            price(plan)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(plan.highlights, id: \.self) { bullet($0) }
            }
            PMButton(offersTrial ? L("Start free trial") : LF("Choose %@", plan.name), trailingIcon: "arrow-right",
                     variant: featured ? .primary : .outline, fullWidth: true) {
                opened = plan
                PlanPurchase.start(plan: plan, cycle: cycle, openURL: openURL)
            }
            .disabled(!canChoose)
            .accessibilityLabel(offersTrial ? "\(L("Start free trial")): \(plan.name)" : LF("Choose %@", plan.name))
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash(plan.accent, featured ? 30 : 16), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous).strokeBorder(featured ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
        .cardShadow()
        .opacity(canChoose ? 1 : 0.7)
    }

    /// PLACEHOLDER prices (PlanCatalog): the App Store's replace them.
    private func price(_ plan: PlanCatalogEntry) -> some View {
        let savings = PlanCatalog.usd(plan.annualSavings)
        return VStack(alignment: .leading, spacing: 6) {
            if cycle == .annual {
                Text(LF("%@ USD a year paid monthly", PlanCatalog.usd(plan.monthly * 12)))
                    .font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkSoft).strikethrough(true, color: Theme.pink)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(PlanCatalog.usd(plan.price(cycle))).font(.brandHeading(36, relativeTo: .largeTitle)).foregroundStyle(Theme.inkStrong)
                Text(cycle == .annual ? L("USD / year") : L("USD / month")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkSoft)
            }
            Text(cycle == .annual
                 ? (offersTrial ? L("14 days free, then billed yearly") : L("Billed yearly · cancel anytime"))
                 : (offersTrial ? LF("14 days free, then %@ USD each month", PlanCatalog.usd(plan.monthly)) : L("Billed monthly · cancel anytime")))
                .font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            Text(cycle == .annual
                 ? LF("≈ %1$@ USD / month · Save %2$@", PlanCatalog.usd(plan.annualPerMonth), savings)
                 : LF("Save %@ a year with annual", savings))
                .font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.blue)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Theme.wash(Theme.lime, 30), in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.lime, lineWidth: Theme.borderWidth))
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface.opacity(0.7), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Glyph("check", size: 16).foregroundStyle(Theme.blue).padding(.top, 1)
            Text(L(text)).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var freeCard: some View {
        Card(padding: 20, tint: Hue.mint.color) {
            Text(L("NO CARD NEEDED").uppercased())
                .font(.brandText(11, weight: .heavy)).tracking(11 * 0.12).foregroundStyle(Theme.inkOnBright)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Hue.mint.color, in: Capsule())
            Text(L("Free")).font(.brandHeading(28, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
            Text(L("1 user · 1 location · 1 GB")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blue)
            Text(L("Work on your own at one location with the core workspace. Upgrade whenever your team grows."))
                .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            bullet("1 user · 1 location · 1 GB")
            bullet("No Olfato AI")
            Text(L("No charges")).font(.brandHeading(24, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
            if canChoose {
                PMButton(workspace == nil ? L("Start on Free") : L("Continue on Free"), systemImage: "leaf", variant: .outline, fullWidth: true, isWorking: startingFree) {
                    if workspace != nil {
                        movingToFree = true
                    } else {
                        Task { await startFree() }
                    }
                }
            }
        }
        .sheet(isPresented: $movingToFree) {
            if let workspace {
                WorkspaceFreePlanSheet(workspace: workspace) {
                    await check()
                }
            }
        }
    }

    private func startFree() async {
        startingFree = true
        defer { startingFree = false }
        do {
            let _: EmptyResponse = try await API.post("/provider-subscriptions/free", body: ["newWorkspace": true])
            await store.load(showLoading: false)
            if let onClose { onClose() }
        } catch {
            Toast.error(error, fallback: L("Could not start the Free plan."))
        }
    }

    private var enterpriseCard: some View {
        let enterprise = PlanCatalog.enterprise
        return Card(padding: 20, tint: Theme.lavender) {
            Text(L(enterprise.badge).uppercased())
                .font(.brandText(11, weight: .heavy)).tracking(11 * 0.12).foregroundStyle(Theme.inkStrong)
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Theme.lavender, in: Capsule())
            Text(L("Enterprise")).font(.brandHeading(28, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
            Text(L(enterprise.summary)).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blue)
            Text(L(enterprise.description)).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            ForEach(enterprise.highlights, id: \.self) { bullet($0) }
            Text(L("Quote")).font(.brandHeading(24, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
            Text(L("Quote based on locations, users, and migration scope.")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            PMButton(L("Talk to sales"), trailingIcon: "arrow-right", variant: .outline, fullWidth: true) { openURL(PlanPurchase.salesURL) }
        }
    }

    private var includedCard: some View {
        Card(padding: 20) {
            Text(L("Every plan has the whole workspace")).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
            Text(L("Plans differ in people, locations, storage and Olfato AI.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(PlanCatalog.everyPlanIncludes, id: \.self) { bullet($0) }
            }
        }
    }

    @ViewBuilder private var footer: some View {
        PMButton(L("I already did: check again"), variant: .outline, fullWidth: true, isWorking: checking) { Task { await check() } }
        if let onClose {
            PMButton(L("Not now"), variant: .ghost, fullWidth: true) { onClose() }
        } else {
            if store.workspaces.count > 1 {
                PMButton(L("Choose another business"), systemImage: "arrow-left-right", variant: .outline, fullWidth: true) { store.leaveToChooser() }
            }
            PMButton(L("Sign out"), systemImage: "log-out", variant: .outline, fullWidth: true) { Task { await session.signOut() } }
        }
    }

    // MARK: Checking

    /// Reads the business again: paid, the gate opens setup (or the workspace) on its own.
    private func check() async {
        checking = true
        defer { checking = false }
        // Stripe first, so a plan just paid there opens without waiting for its webhook.
        if workspace != nil { await WorkspaceAccess.askStripe() }
        // The plans stay open when it fails, so it says why here.
        if let error = await store.load(showLoading: false), !(error is CancellationError) {
            Toast.error(error)
        } else if let current = store.current, WorkspaceAccess.isOpen(current) {
            if let onClose { onClose() }
        } else if opened != nil {
            Toast.show(L("No active plan found yet. If you just paid, wait a moment and try again."))
        }
    }
}
