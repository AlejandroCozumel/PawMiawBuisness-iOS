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
//  Plans are chosen in the app (OnboardPlansScreen; the purchase itself is the
//  web's checkout for now, PlanPurchase); "Pay now" opens Stripe's page for the
//  bill that is owed, and changing a running plan is the web's Subscription page.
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

    // MARK: Words

    /// Free, Starter, Business, Clínica (the Subscription page's names).
    static func planName(_ plan: String?) -> String? {
        switch plan {
        case "free": L("Free@plan")
        case "basic": L("Starter@plan")
        case "pro": L("Business@plan")
        case "enterprise": L("Clinic@plan")
        default: nil
        }
    }

    /// "4 de noviembre" (this year) or "4 de noviembre de 2027", on the business's clock.
    static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = .app
        f.timeZone = Workspace.shared.timeZone
        let sameYear = DateText.calendar.component(.year, from: date) == DateText.calendar.component(.year, from: Date())
        f.setLocalizedDateFormatFromTemplate(sameYear ? "dMMMM" : "dMMMMyyyy")
        return f.string(from: date)
    }

    /// A trial with no card on file (`billingHasPaymentMethod == false`): what happens when it ends.
    static func noCardTrialWords(_ end: Date) -> String {
        LF("Your free trial ends on %@. Add a card before then to keep your plan; if you don't, nothing is charged and the business moves to the Free plan (one person and one location), or pauses if your team is bigger.", day(end))
    }

    /// The paused screen's title and text for whoever manages the plan (§3.2).
    static func lockedWords(_ w: ProviderWorkspace) -> (title: String, text: String) {
        let date = since(w).map(day)
        switch reason(w) {
        case "trial_ended":
            return (date.map { LF("Your trial ended on %@", $0) } ?? L("Your trial ended"),
                    LF("Everything you added is saved. Choose a plan to keep using %@.", w.name))
        case "payment_failed":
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
            return (L("Start your 14-day trial"), L("Pick a plan: the 14-day trial needs no card. Then set up your business details and hours."))
        }
    }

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

    /// "Revisar otra vez", and coming back to the app: Stripe is asked about the plan now, so a
    /// payment its webhook hasn't brought yet opens the business at once. Never fails: an older
    /// server, or Stripe being slow, only means the saved status is read after it.
    static func askStripe() async {
        let _: RefreshAnswer? = try? await API.post("/provider-subscriptions/stripe/refresh")
    }

    /// A plan worth asking Stripe about on returning: paused, or a payment being retried.
    static func inTrouble(_ w: ProviderWorkspace?) -> Bool {
        guard let w, knowsAccess(w) else { return false }
        return !isOpen(w) || phase(w) == "payment_retrying"
    }

    /// "Pay now": Stripe's page for the bill that is owed, the plans on the web, or (nothing owed) a fresh look.
    static func payNow(_ openURL: OpenURLAction) async {
        do {
            let answer: PayNowAnswer = try await API.post("/provider-subscriptions/stripe/pay-now")
            switch answer.kind {
            case "invoice":
                if let url = answer.url.flatMap(URL.init(string:)) { openURL(url) } else { openURL(billingURL) }
            case "checkout":
                openURL(billingURL)
            default:
                await Workspace.shared.load()
            }
        } catch {
            Toast.error(error)
        }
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
                    let pays = WorkspaceAccess.reason(current) == "payment_failed"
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
                        OnboardPlansScreen(workspace: current) { choosingPlan = false }.presentationSizing(.page)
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
/// the trial's last 3 days, a payment being retried, a cancelled plan's last 7
/// days, and a smaller plan booked for the period's end.
struct WorkspacePlanBanners: View {
    let workspace: ProviderWorkspace
    @Environment(\.openURL) private var openURL
    @State private var paying = false

    private static let day: TimeInterval = 24 * 3600

    var body: some View {
        if WorkspaceAccess.managesPlan(workspace), WorkspaceAccess.isOpen(workspace) {
            let now = Date()
            let phase = WorkspaceAccess.phase(workspace)
            let until = WorkspaceAccess.until(workspace)
            if phase == "trial", let until, until > now, until.timeIntervalSince(now) <= 3 * Self.day {
                // A trial started with no card: nothing is charged, and the business moves to Free (or pauses).
                let noCard = workspace.billingHasPaymentMethod == false
                NoticeCard(tone: .custom(Theme.mango),
                           title: noCard ? WorkspaceAccess.noCardTrialWords(until) : LF("Your free trial ends on %@.", WorkspaceAccess.day(until)),
                           message: noCard ? nil : L("Then your plan is charged to your card."), icon: "calendar-clock", look: .banner,
                           actionTitle: L("Review plan"), action: { openURL(WorkspaceAccess.billingURL) })
            }
            if phase == "payment_retrying" {
                NoticeCard(tone: .problem, title: L("Your last payment didn’t go through."),
                           message: until.map { LF("Update your card by %1$@ or %2$@ pauses.", WorkspaceAccess.day($0), workspace.name) } ?? LF("Update your card or %@ pauses.", workspace.name),
                           icon: "credit-card", look: .banner,
                           actionTitle: WorkspaceAccess.mayPayNow(workspace) ? L("Update card and pay") : L("Review plan"), actionVariant: .primary, isWorking: paying,
                           action: {
                               // An older server has no card flow: the web's Subscription page instead.
                               guard WorkspaceAccess.mayPayNow(workspace) else { openURL(WorkspaceAccess.billingURL); return }
                               paying = true
                               Task { await WorkspaceAccess.updateCard(openURL); paying = false }
                           })
            }
            if phase == "cancel_pending", let until, until > now, until.timeIntervalSince(now) <= 7 * Self.day {
                NoticeCard(tone: .custom(Theme.mango), title: LF("Your plan ends on %@.", WorkspaceAccess.day(until)),
                           message: L("Everything stays saved."), icon: "calendar-x", look: .banner,
                           actionTitle: L("Keep my plan"), action: { openURL(WorkspaceAccess.billingURL) })
            }
            if let plan = WorkspaceAccess.planName(workspace.planPending), let at = DateText.parse(workspace.planPendingAt) {
                NoticeCard(tone: .info, title: LF("On %1$@ %2$@ moves to %3$@.", WorkspaceAccess.day(at), workspace.name, plan),
                           icon: "repeat", look: .banner, actionTitle: L("Review@plan"), action: { openURL(WorkspaceAccess.billingURL) })
            }
        }
    }
}
