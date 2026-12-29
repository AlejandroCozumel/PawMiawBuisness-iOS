//
//  PlansScreen.swift
//  PawMiawNegocios
//
//  Choose the plan, setup's first bar (web components/app/provider-activation-panel.tsx):
//  the same header and one big button as every drawer. Monthly / Annual, the plans as
//  tiles with one chosen (Business to start with), Enterprise as a quote, and what every
//  plan has. The free days are for someone who never had a plan (`access.hadPlan == false`).
//  A paid plan goes through `PlanPurchase.start`, which for now opens the web's checkout;
//  coming back, "Check again" reads the workspace again (the app also does on returning
//  from the background). Free starts here (`POST /provider-subscriptions/free`).
//
//  Shown in place of the workspace for a business that never paid, and as a sheet
//  from the paused screen ("Choose a plan") and from "Open my business".
//

import SwiftUI

struct OnboardPlansScreen: View {
    /// The business, or nil for someone who has none yet (the web's checkout makes it).
    let workspace: ProviderWorkspace?
    /// Presented as a sheet: the way out, instead of the account's.
    var onClose: (() -> Void)? = nil

    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.openURL) private var openURL
    @State private var cycle: PlanCycle = .monthly
    /// A plan's key, or "free".
    @State private var chosen = PlanCatalog.featuredKey
    @State private var opened: PlanCatalogEntry?
    @State private var checking = false
    @State private var startingFree = false
    @State private var movingToFree = false
    @State private var leaving = false
    @State private var wide = false

    /// Free days only for someone who never had a plan (the server says so in `access.hadPlan`).
    private var offersTrial: Bool {
        guard let workspace else { return true }
        if let hadPlan = workspace.access?.hadPlan { return !hadPlan }
        return workspace.billingProvider == nil
    }

    /// Only the owner or whoever manages billing buys the plan.
    private var canChoose: Bool { workspace.map(WorkspaceAccess.managesPlan) ?? true }
    private var isFree: Bool { chosen == "free" }
    private var plan: PlanCatalogEntry? { PlanCatalog.plans.first { $0.key == chosen } }

    var body: some View {
        ProviderModal(title: offersTrial ? L("Choose your plan") : L("Choose a plan to reopen your workspace"), primaryTitle: buttonTitle, isWorking: startingFree,
                      cancelTitle: onClose == nil ? L("Leave") : L("Cancel"),
                      steps: offersTrial ? ModalSteps(OnboardPage.names, current: 0) : nil,
                      primaryHint: canChoose ? nil : L("Your role can view this workspace, but only a billing manager can activate the subscription."),
                      onCancel: { if let onClose { onClose() } else { leaving = true } }, onPrimary: start) {
            VStack(alignment: .leading, spacing: 16) {
                OnboardLine(offersTrial ? L("14 days free. No card.") : L("Everything you had is saved."))
                if let opened { returnNotice(opened) }
                Segmented(options: [
                    .init(value: PlanCycle.monthly, title: L("Monthly")),
                    .init(value: PlanCycle.annual, title: L("Annual") + " · " + L("2 months free")),
                ], selection: $cycle, look: .raised, label: L("Billing cycle"), fill: true)
                FilledGrid(minimum: 250, fills: true) {
                    ForEach(PlanCatalog.plans) { tile($0) }
                    freeTile
                }
                enterprise
                StitchedDivider()
                included
                if opened == nil {
                    Button { Task { await check() } } label: {
                        HStack(spacing: 8) {
                            Text(L("Already paid on the web? Check again")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blueText)
                            if checking { ProgressView().controlSize(.small) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(checking)
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width >= 512 } action: { wide = $0 }
        }
        .environment(\.modalAsPage, onClose == nil)
        .onboardLeave($leaving)
        .sheet(isPresented: $movingToFree) {
            if let workspace { WorkspaceFreePlanSheet(workspace: workspace) { await check() } }
        }
    }

    private var buttonTitle: String {
        if isFree { return workspace == nil ? L("Start on Free") : L("Continue on Free") }
        return offersTrial ? L("Start 14 days free") : LF("Choose %@", plan?.name ?? "")
    }

    private func start() {
        if isFree {
            if workspace != nil { movingToFree = true } else { Task { await startFree() } }
        } else if let plan {
            opened = plan
            PlanPurchase.start(plan: plan, cycle: cycle, openURL: openURL)
        }
    }

    // MARK: The tiles

    private func returnNotice(_ plan: PlanCatalogEntry) -> some View {
        NoticeCard(tone: .info, title: LF("Finish %@ in Safari, then come back here.", plan.name),
                   message: L("Once you finish there, this business opens here on its own. If it doesn’t, check again."),
                   icon: "external-link", look: .banner, actionTitle: L("Check again"), actionVariant: .primary, isWorking: checking,
                   action: { Task { await check() } })
    }

    /// PLACEHOLDER prices (PlanCatalog): the App Store's replace them.
    private func tile(_ plan: PlanCatalogEntry) -> some View {
        planTile(key: plan.key, name: plan.name, summary: L(plan.summary), price: PlanCatalog.usd(plan.price(cycle)),
                 unit: cycle == .annual ? L("USD / year") : L("USD / month"), highlights: plan.highlights)
    }

    private var freeTile: some View {
        planTile(key: "free", name: L("Free"), summary: L(PlanCatalog.freePlan.summary), price: PlanCatalog.usd(0), unit: L("No card, no end date"),
                 highlights: ["The whole workspace for one person", "No Olfato AI", "Move up when your team grows"])
    }

    private func planTile(key: String, name: String, summary: String, price: String, unit: String, highlights: [String]) -> some View {
        let on = chosen == key
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        let cost = VStack(alignment: wide ? .leading : .trailing, spacing: 0) {
            Text(price).font(.brandHeading(wide ? 28 : 22, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
            Text(unit).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
        }
        return Button {
            withAnimation(.easeOut(duration: 0.2)) { chosen = key }
        } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 12) {
                    ChoiceTick(on: on)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.brandHeading(19, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                        Text(summary).font(Theme.text(13, weight: .medium)).foregroundStyle(Theme.inkSoft)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if !wide { cost.multilineTextAlignment(.trailing) }
                }
                if wide { cost }
                if wide || on {
                    VStack(alignment: .leading, spacing: 6) { ForEach(highlights, id: \.self) { bullet($0) } }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 68, maxHeight: .infinity, alignment: .topLeading)
            .background(on ? AnyShapeStyle(Theme.wash(Hue.sky.color, 14)) : AnyShapeStyle(Theme.surface), in: shape)
            .overlay(shape.strokeBorder(on ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(!canChoose)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Glyph("check", size: 15).foregroundStyle(Theme.blue).padding(.top, 1)
            Text(L(text)).font(Theme.text(14)).foregroundStyle(Theme.inkStrong)
                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var enterprise: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Enterprise")).font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Text(L("Groups and chains")).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
            }
            Spacer(minLength: 8)
            OnboardLink(title: L("Talk to sales")) { openURL(PlanPurchase.salesURL) }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
    }

    private var included: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Every plan has the whole workspace")).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
            FilledGrid(minimum: 230, spacing: 8) { ForEach(PlanCatalog.everyPlanIncludes, id: \.self) { bullet($0) } }
        }
    }

    // MARK: Starting and checking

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
