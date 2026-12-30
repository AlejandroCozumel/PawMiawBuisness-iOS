//
//  WorkspaceAccess.swift
//  PawMiawNegocios
//
//  Whether the business is open, and why not: the one reading the gate, the
//  read-only strip, Home's plan banners and the Subscription page use. The
//  server decides it and sends `access` with every workspace
//  (paw-miaw-backend src/lib/workspace-access.ts; PawMiawIos
//  docs/provider-plan-lifecycle-audit.md §3.2 and §6). A server from before
//  `access` gets the old reading of `billingStatus` instead.
//
//  Plans are chosen and bought in the app (OnboardPlansScreen, PlanPurchase). A plan
//  bought in a store is changed, cancelled and paid there; one paid on the web keeps
//  Stripe's pages ("Pay now", the card) and the web's Subscription page.
//

import SwiftUI

/// The server's `access` (every field optional: an older server sends none of it).
struct WorkspaceServerAccess: Codable, Hashable {
    let open: Bool?
    /// trial | active | payment_retrying | cancel_pending | free | locked
    /// (`free`: the Free plan, open with no end date and nothing to pay.)
    let phase: String?
    /// never_paid | trial_ended | payment_failed | plan_ended | refunded (locked only)
    let reason: String?
    /// Open phases: the trial end, the end of the grace days, the renewal, or the day a cancelled plan ends.
    let until: String?
    /// Locked: when it closed.
    let since: String?
    let hadPlan: Bool?
    /// When the payment failed (while it is retried, and once paused for it). Stripe has
    /// already moved the period's end a month ahead by then, so never date it from that.
    let paymentFailedAt: String?
}

@MainActor
enum WorkspaceAccess {
    // MARK: The reading

    /// The server sent `access` (it knows the paused states, read-only and `/pay-now`).
    /// An older server doesn't: it refuses a paused business's reads and has no Pay now,
    /// so the app shows the old locked screen there, as the web and Android do.
    static func knowsAccess(_ w: ProviderWorkspace) -> Bool { w.access != nil }

    /// The tools are open (the server's word; else the old reading of the plan).
    static func isOpen(_ w: ProviderWorkspace) -> Bool {
        if let open = w.access?.open { return open }
        return legacyOpen(w)
    }

    /// trial | active | payment_retrying | cancel_pending | free | locked
    static func phase(_ w: ProviderWorkspace) -> String {
        if !isOpen(w) { return "locked" }
        if let phase = w.access?.phase, phase != "locked" { return phase }
        switch w.billingStatus {
        case "free": return "free"
        case "trialing": return "trial"
        case "grace_period", "past_due": return "payment_retrying"
        case "canceled": return "cancel_pending"
        default: return "active"
        }
    }

    /// Why it is locked (nil while open).
    static func reason(_ w: ProviderWorkspace) -> String? {
        guard !isOpen(w) else { return nil }
        if let reason = w.access?.reason { return reason }
        guard w.billingProvider != nil else { return "never_paid" }
        switch w.billingStatus {
        case "trialing": return "trial_ended"
        case "past_due", "grace_period": return "payment_failed"
        case "canceled", "expired": return "plan_ended"
        default: return "never_paid"
        }
    }

    /// An open phase's date: the trial end, the grace end, the renewal, the day a cancelled plan ends.
    static func until(_ w: ProviderWorkspace) -> Date? {
        if let date = DateText.parse(w.access?.until) { return date }
        guard w.access == nil else { return nil }
        return DateText.parse(w.billingStatus == "trialing" ? (w.trialEndsAt ?? w.currentPeriodEndsAt) : w.currentPeriodEndsAt)
    }

    /// When it closed.
    static func since(_ w: ProviderWorkspace) -> Date? {
        if let date = DateText.parse(w.access?.since) { return date }
        guard w.access == nil else { return nil }
        return DateText.parse(w.billingStatus == "trialing" ? w.trialEndsAt : w.currentPeriodEndsAt)
    }

    /// The owner, or whoever has billing.manage: plan buttons and banners are for them.
    static func managesPlan(_ w: ProviderWorkspace) -> Bool {
        w.canManagePlan ?? w.effectivePermissions.contains(Permission.billingManage.rawValue)
    }

    /// Owners and admins may still read a paused business (D2); the server refuses every write.
    static func mayReadWhileLocked(_ w: ProviderWorkspace) -> Bool {
        knowsAccess(w) && (w.role == "owner" || w.role == "admin") && reason(w) != "never_paid"
    }

    /// "Pay now" (Stripe's page for the bill owed) needs a server with `/pay-now`.
    static func mayPayNow(_ w: ProviderWorkspace) -> Bool { knowsAccess(w) }

    /// Days left of a free trial, as the web counts them: the last day reads 1, never 0.
    static func trialDaysLeft(_ w: ProviderWorkspace, now: Date = Date()) -> Int? {
        guard phase(w) == "trial", let end = until(w) ?? DateText.parse(w.trialEndsAt) else { return nil }
        if end <= now { return 0 }
        let calendar = DateText.calendar
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: end)).day ?? 0
        return max(1, days)
    }

    /// The old reading (web lib/provider-workspace-access.ts before `access`).
    private static func legacyOpen(_ w: ProviderWorkspace) -> Bool {
        guard let status = w.billingStatus, w.billingProvider != nil else { return false }
        switch status {
        case "active", "grace_period", "free":
            return true
        case "canceled":
            return (DateText.parse(w.currentPeriodEndsAt) ?? .distantPast) > Date()
        case "trialing":
            return (DateText.parse(w.trialEndsAt) ?? .distantPast) > Date()
        default:
            return false
        }
    }

    /// Paid on the web (Stripe), or in a store.
    static func onStripe(_ w: ProviderWorkspace) -> Bool { w.billingProvider == "stripe" }
    static func onAppStore(_ w: ProviderWorkspace) -> Bool { w.billingProvider == "apple_iap" }
    static func onGooglePlay(_ w: ProviderWorkspace) -> Bool { w.billingProvider == "google_play" }

    // MARK: Words

    /// Free, Starter, Business, Clínica (the Subscription page's names).
    static func planName(_ plan: String?) -> String? {
        switch plan {
        case "free": L("Free@plan")
        case "basic": L("Starter@plan")
        case "pro": L("Business@plan")
        case "clinic": L("Clinic@plan")
        default: nil
        }
    }

    /// "4 de noviembre" (this year, or near: a week of free days over New Year) or "4 de noviembre de 2027",
    /// on the business's clock.
    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .app
        f.timeZone = Workspace.shared.timeZone
        let sameYear = DateText.calendar.component(.year, from: date) == DateText.calendar.component(.year, from: Date())
            || abs(date.timeIntervalSinceNow) < 90 * 86_400
        f.setLocalizedDateFormatFromTemplate(sameYear ? "dMMMM" : "dMMMMyyyy")
        return f.string(from: date)
    }

    /// The free days have no card (`billingHasPaymentMethod == false`): what happens when they end.
    static func noCardTrialWords(_ end: Date) -> String {
        LF("Your free days end on %@. Nothing is charged: choose a plan, or continue on Free.", day(end))
    }

    /// The paused screen's title and text for whoever manages the plan (§3.2).
    static func lockedWords(_ w: ProviderWorkspace) -> (title: String, text: String) {
        let date = since(w).map(day)
        switch reason(w) {
        case "trial_ended":
            return (date.map { LF("Your free days ended on %@", $0) } ?? L("Your free days ended"),
                    LF("Everything you added is saved. Choose a plan, or continue on Free, and %@ opens again.", w.name))
        case "payment_failed":
            if onAppStore(w) || onGooglePlay(w) {
                return (L("We couldn’t charge your plan"), LF("The store couldn’t charge it and %1$@ is paused. Update how you pay in %2$@ and it opens again, just as you left it.", w.name, storeName(w)))
            }
            // The day the payment failed (the server's); without it the sentence has no date.
            let due = DateText.parse(w.access?.paymentFailedAt).map(day)
            return (L("We couldn’t charge your plan"),
                    due.map { LF("The payment of %1$@ didn’t go through and %2$@ is paused. Update the card or pay the bill, and it opens right away, just as you left it.", $0, w.name) }
                        ?? LF("The last payment didn’t go through and %@ is paused. Update the card or pay the bill, and it opens right away, just as you left it.", w.name))
        case "plan_ended":
            return (date.map { LF("Your plan ended on %@", $0) } ?? L("Your plan ended"),
                    LF("Everything is saved. Choose a plan and %@ opens again.", w.name))
        case "refunded":
            return (L("Your plan was refunded"), LF("Choose a plan to reopen %@.", w.name))
        default:
            return (L("Choose your plan"), L("Pick a plan, or start on Free. Then set up your business details and hours."))
        }
    }

    static func storeName(_ w: ProviderWorkspace) -> String { onGooglePlay(w) ? "Google Play" : "App Store" }

    // MARK: Paying

    static var billingURL: URL { APIConfig.webOrigin.appendingPathComponent("provider/billing") }

    private struct PayNowAnswer: Decodable {
        let kind: String
        let url: String?
    }

    private struct CardAnswer: Decodable { let url: String }

    /// "Actualizar tarjeta": Stripe's page saves a new card for the plan, which then pays the bill
    /// owed and every renewal (paying the bill alone keeps the old card on file for the next one;
    /// paw-miaw-backend `applyUpdatedCard`). Returns false when there is no plan left to put a card
    /// on (the workspace is read again, so the plans show); an older server opens the web's page.
    @discardableResult
    static func updateCard(_ openURL: OpenURLAction) async -> Bool {
        do {
            let answer: CardAnswer = try await API.post("/provider-subscriptions/stripe/card", body: ["returnPath": "/provider/billing"])
            if let url = URL(string: answer.url) { openURL(url) }
            return true
        } catch let error as APIError where error.code == "plan_missing" {
            await Workspace.shared.load()
            return false
        } catch let error as APIError where error.status == 404 {
            openURL(billingURL)
            return true
        } catch {
            Toast.error(error)
            return true
        }
    }

    private struct RefreshAnswer: Decodable { let asked: Bool? }

    /// "Revisar otra vez", and coming back to the app: Stripe or the store is asked about the plan now,
    /// so a payment its webhook hasn't brought yet opens the business at once. Never fails: an older
    /// server, or a store being slow, only means the saved status is read after it.
    static func askStore() async {
        let _: RefreshAnswer? = try? await API.post("/provider-subscriptions/stripe/refresh")
    }

    /// A plan worth asking Stripe about on returning: paused, or a payment being retried.
    static func inTrouble(_ w: ProviderWorkspace?) -> Bool {
        guard let w, knowsAccess(w) else { return false }
        return !isOpen(w) || phase(w) == "payment_retrying"
    }

    /// "Pay now": Stripe's page for the bill that is owed, or (nothing owed) a fresh look.
    /// Returns true when no plan is left to pay, so one has to be chosen.
    static func payNow(_ openURL: OpenURLAction) async -> Bool {
        do {
            let answer: PayNowAnswer = try await API.post("/provider-subscriptions/stripe/pay-now")
            switch answer.kind {
            case "invoice":
                if let url = answer.url.flatMap(URL.init(string:)) { openURL(url) } else { openURL(billingURL) }
            case "checkout":
                await Workspace.shared.load()
                return true
            default:
                await Workspace.shared.load()
            }
        } catch {
            Toast.error(error)
        }
        return false
    }
}

// MARK: - Read-only strip

/// Across the top of the shell while an owner or admin reads a paused business:
/// "{business} está en pausa · solo lectura", and the way to reopen it for whoever manages the plan.
struct WorkspaceReadOnlyStrip: View {
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.openURL) private var openURL
    @State private var paying = false
    @State private var choosingPlan = false

    var body: some View {
        if workspace.readOnly, let current = workspace.current {
            HStack(spacing: 10) {
                Button { workspace.leaveReadOnly() } label: {
                    HStack(spacing: 8) {
                        Glyph("lock", size: 16)
                        Text(LF("%@ is paused · read-only", current.name))
                            .font(Theme.text(14, weight: .bold))
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                    .foregroundStyle(Theme.inkStrong)
                    .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(L("Shows why the business is paused."))
                if WorkspaceAccess.managesPlan(current) {
                    let pays = WorkspaceAccess.reason(current) == "payment_failed" && WorkspaceAccess.onStripe(current)
                    PMButton(pays ? L("Update card and pay") : L("Choose a plan"), variant: .primary, size: .compact, isWorking: paying) {
                        if pays {
                            paying = true
                            Task {
                                let opened = await WorkspaceAccess.updateCard(openURL)
                                paying = false
                                if !opened { choosingPlan = true }
                            }
                        } else {
                            choosingPlan = true
                        }
                    }
                    .fixedSize()
                    .sheet(isPresented: $choosingPlan) {
                        OnboardPlansScreen(workspace: current, onClose: { _ in choosingPlan = false }).presentationSizing(.page)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background { Rectangle().fill(Theme.wash(Theme.mango, 30)).ignoresSafeArea(edges: .top) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.mix(Theme.mango, 55, with: Theme.borderSoft)).frame(height: 1) }
        }
    }
}

// MARK: - Plan banners (Home)

/// What is about to close, before it does (§3.2), for whoever manages the plan:
/// the last 3 free days, a payment being retried, a cancelled plan's last 7
/// days, and a smaller plan booked for the period's end.
struct WorkspacePlanBanners: View {
    let workspace: ProviderWorkspace
    @Environment(\.openURL) private var openURL
    @State private var paying = false
    @State private var choosingPlan = false

    private static let day: TimeInterval = 24 * 3600

    /// The plan, where it is paid: the store's page, the web's, or the plans here.
    private func review() {
        if WorkspaceAccess.onStripe(workspace) { openURL(WorkspaceAccess.billingURL) }
        else if WorkspaceAccess.onAppStore(workspace) { PlanPurchase.manage() }
        else { choosingPlan = true }
    }

    private var phase: String { WorkspaceAccess.phase(workspace) }
    private var until: Date? { WorkspaceAccess.until(workspace) }
    private var google: Bool { WorkspaceAccess.onGooglePlay(workspace) }
    private var inStore: Bool { google || WorkspaceAccess.onAppStore(workspace) }
    private var timeLeft: TimeInterval { until.map { $0 > Date() ? $0.timeIntervalSinceNow : .infinity } ?? .infinity }

    private var trialEnds: Bool { phase == "trial" && timeLeft <= 3 * Self.day }
    private var retrying: Bool { phase == "payment_retrying" }
    private var planEnds: Bool { phase == "cancel_pending" && timeLeft <= 7 * Self.day }

    var body: some View {
        // Nothing to say leaves no gap on the page.
        if WorkspaceAccess.managesPlan(workspace), WorkspaceAccess.isOpen(workspace), trialEnds || retrying || planEnds || workspace.planPending != nil {
            VStack(spacing: 12) {
                if trialEnds, let until { trialCard(WorkspaceAccess.day(until)) }
                if retrying { paymentCard }
                if planEnds, let until { endCard(WorkspaceAccess.day(until)) }
                if let plan = WorkspaceAccess.planName(workspace.planPending), let at = DateText.parse(workspace.planPendingAt) { changeCard(plan, WorkspaceAccess.day(at)) }
            }
            .sheet(isPresented: $choosingPlan) {
                OnboardPlansScreen(workspace: workspace, onClose: { _ in choosingPlan = false }).presentationSizing(.page)
            }
        }
    }

    /// The free days have no card: nothing is charged, and the business moves to Free (or pauses).
    private func trialCard(_ day: String) -> some View {
        let noCard = workspace.billingHasPaymentMethod == false
        return NoticeCard(tone: .custom(Theme.mango), title: noCard ? LF("Your free days end on %@.", day) : LF("Your free trial ends on %@.", day),
                          message: noCard ? L("Nothing is charged. Choose a plan, or continue on Free.") : L("Then your plan is charged to your card."),
                          icon: "calendar-clock", look: .banner, actionTitle: noCard ? L("Choose a plan") : L("Review plan"), action: { review() })
    }

    private func endCard(_ day: String) -> some View {
        let act: (() -> Void)? = google ? nil : { review() }
        return NoticeCard(tone: .custom(Theme.mango), title: LF("Your plan ends on %@.", day), message: L("Everything stays saved."), icon: "calendar-x", look: .banner,
                          actionTitle: google ? nil : L("Keep my plan"), action: act)
    }

    private func changeCard(_ plan: String, _ day: String) -> some View {
        NoticeCard(tone: .info, title: LF("On %1$@ %2$@ moves to %3$@.", day, workspace.name, plan), icon: "repeat", look: .banner,
                   actionTitle: L("Review@plan"), action: { review() })
    }

    private var paymentCard: some View {
        let cards = !inStore && WorkspaceAccess.mayPayNow(workspace)
        let button: String? = google ? nil : inStore ? L("Open the App Store") : cards ? L("Update card and pay") : L("Review plan")
        let act: (() -> Void)? = google ? nil : { pay(cards) }
        return NoticeCard(tone: .problem, title: L("Your last payment didn’t go through."), message: paymentWords, icon: "credit-card", look: .banner,
                          actionTitle: button, actionVariant: .primary, isWorking: paying, action: act)
    }

    private var paymentWords: String {
        let day = until.map(WorkspaceAccess.day), name = workspace.name, store = WorkspaceAccess.storeName(workspace)
        if inStore {
            return day.map { LF("Update how you pay in %1$@ by %2$@ or %3$@ pauses.", store, $0, name) } ?? LF("Update how you pay in %1$@ or %2$@ pauses.", store, name)
        }
        return day.map { LF("Update your card by %1$@ or %2$@ pauses.", $0, name) } ?? LF("Update your card or %@ pauses.", name)
    }

    private func pay(_ cards: Bool) {
        // An older server has no card flow: the web's Subscription page instead.
        guard cards else { review(); return }
        paying = true
        Task { await WorkspaceAccess.updateCard(openURL); paying = false }
    }
}
