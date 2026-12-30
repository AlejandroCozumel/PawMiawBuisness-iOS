//
//  BillingScreen.swift
//  PawMiawNegocios
//
//  Subscription: the plan the business is on and until when, what it holds and how
//  much of it is used, what it costs, and what to do next. During the free days: the
//  days left, that nothing is charged, and the two ways on (stay on the plan, or
//  continue on Free). Plans are chosen and bought in the app (OnboardPlansScreen,
//  PlanPurchase); a plan bought in a store is managed there; one paid on the web keeps
//  its card and its receipts here, and Stripe's pages for the rest.
//

import SwiftUI

struct BillingScreen: View {
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.openURL) private var openURL
    @Environment(\.leaveTeamEditor) private var leaveTeamEditor
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var billing: CashBillingSummary?
    @State private var billingError: String?
    @State private var billingLoading = false
    @State private var members: Int?
    /// Paused: on Free they take no place; on a paid plan the server still counts them.
    @State private var waitingPeople = 0
    @State private var invitations: Int?
    @State private var switching: String?
    @State private var paying = false
    @State private var offer: PlanOffer?
    @State private var prices: [String: String] = [:]
    /// The plans, or "Continue on Free".
    @State private var sheet: Sheet?

    private enum Sheet: String, Identifiable { case plans, free; var id: String { rawValue } }

    private var current: ProviderWorkspace? { workspace.current }
    private var canView: Bool { (current?.canManagePlan ?? false) || workspace.moneyLevel >= .finances }
    private var canManage: Bool { current?.canManagePlan ?? workspace.can(.billingManage) }
    private var onStripe: Bool { current?.billingProvider == "stripe" }
    /// The Free plan: open, no end date, nothing to pay.
    private var onFree: Bool { current?.plan == "free" || current?.billingStatus == "free" }
    private var store: Bool { current.map { WorkspaceAccess.onAppStore($0) || WorkspaceAccess.onGooglePlay($0) } ?? false }
    /// Our team set the plan up by hand: no card behind it.
    private var byHand: Bool { onStripe && billing != nil && billing?.available == false }
    private var seatsUsed: Int? { members.flatMap { m in invitations.map { m + $0 } } }

    var body: some View {
        PageScroll(refresh: { await load() }) {
            if !canView {
                NoAccessState(message: L("Ask the workspace owner for business finances to see the plan."))
            } else if let current {
                content(current)
            } else {
                EmptyState(systemImage: "building-2", title: L("No workspace is open"), message: L("Open a workspace to see its plan."), panel: true)
            }
        }
        .sheet(item: $sheet) { which in
            if let current {
                switch which {
                case .plans: OnboardPlansScreen(workspace: current, onClose: { _ in sheet = nil; Task { await load() } }).presentationSizing(.page)
                case .free: WorkspaceFreePlanSheet(workspace: current) { await workspace.refresh(); await load() }.presentationSizing(.page)
                }
            }
        }
        .providerPage(L("Subscription"), root: true)
        .reloadsOnScope { await load() }
    }

    private func load() async {
        guard canView, let current else { return }
        await workspace.refresh()
        if canManage, let read = try? await PlanOffer.read() {
            offer = read
            prices = await PlanPurchase.prices(read)
        }
        // Stripe's card and receipts; a store's plan only says how often it is paid.
        if onStripe || store {
            billingLoading = true
            defer { billingLoading = false }
            do {
                billing = try await API.get("/provider-subscriptions/summary")
                billingError = nil
            } catch {
                billingError = errorText(error)
            }
        }
        if workspace.can(.staffView) {
            async let memberList: [CashMember]? = try? await API.get("/provider-workspaces/\(current.clinicId)/members")
            async let invitationList: [CashInvitation]? = try? await API.get("/provider-workspaces/\(current.clinicId)/invitations")
            if let memberList = await memberList, let invitationList = await invitationList {
                let now = Date()
                waitingPeople = memberList.filter { $0.status == "suspended" }.count
                members = onFree ? memberList.count - waitingPeople : memberList.count
                invitations = invitationList.filter { $0.status == "pending" && (DateText.parse($0.expiresAt) ?? .distantPast) > now }.count
            }
        }
    }

    /// A plan paid on the web changes there: the plan, the card, cancelling or keeping it.
    private func openWeb() {
        openURL(APIConfig.webOrigin.appendingPathComponent("provider/billing"))
    }

    // MARK: Content

    @ViewBuilder private func content(_ w: ProviderWorkspace) -> some View {
        ModuleHeader(icon: "circle-dollar-sign", title: L("Subscription"), storageKey: "billing")
        if let notice = notice(w) {
            NoticeCard(tone: notice.tone, title: notice.title, message: notice.body, actionTitle: canManage ? notice.action : nil,
                       actionVariant: notice.payNow ? .primary : .outline, isWorking: notice.payNow && paying, action: canManage && notice.action != nil ? {
                           if notice.payNow {
                               // A new card pays the bill owed and the renewals (WorkspaceAccess.updateCard).
                               paying = true
                               Task { await WorkspaceAccess.updateCard(openURL); paying = false }
                           } else {
                               change(w)
                           }
                       } : nil)
        }
        // A smaller plan booked for the end of the paid period.
        if let pending = WorkspaceAccess.planName(w.planPending), let at = DateText.parse(w.planPendingAt) {
            NoticeCard(tone: .info, title: LF("The plan changes to %1$@ on %2$@", pending, WorkspaceAccess.day(at)),
                       message: L("Until then everything stays as it is."), icon: "repeat",
                       actionTitle: canManage ? L("Review@plan") : nil, action: canManage ? { change(w) } : nil)
        }
        FilledGrid(minimum: 420, spacing: 16, fills: true) {
            planCard(w)
            usageCard(w)
        }
        actions(w)
        includes(w)
        if onStripe { payment(w, statusMeta(w.billingStatus)) }
        if onStripe && !byHand { receipts }
        if workspace.workspaces.count > 1 { workspacesList(w) }
        AuditHistoryCard(entityType: "clinic_billing", entityId: w.organizationId, title: L("Subscription history"), description: L("Every change to the plan, its status, renewal dates and users."))
    }

    /// Where this plan is changed: the web's page, the store's, or the plans here.
    private func change(_ w: ProviderWorkspace) {
        if onStripe, !byHand, WorkspaceAccess.phase(w) != "locked" { openWeb() }
        else if WorkspaceAccess.onAppStore(w), ["cancel_pending", "payment_retrying"].contains(WorkspaceAccess.phase(w)) { PlanPurchase.manage() }
        else { sheet = .plans }
    }

    // MARK: The plan

    private func hue(_ plan: String?) -> Hue { PlanCatalog.entry(plan: plan)?.hue ?? .butter }
    private func icon(_ plan: String?) -> String { PlanCatalog.entry(plan: plan)?.icon ?? "store" }

    private func planCard(_ w: ProviderWorkspace) -> some View {
        let phase = WorkspaceAccess.phase(w), hue = hue(w.plan)
        let daysLeft = WorkspaceAccess.trialDaysLeft(w)
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Glyph(icon(w.plan), size: 26).foregroundStyle(hue.ink)
                    .frame(width: 56, height: 56)
                    .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 0) {
                    Text(WorkspaceAccess.planName(w.plan) ?? L("No plan yet")).font(.brandHeading(28, relativeTo: .title)).foregroundStyle(Theme.inkStrong)
                    Text(daysLeft.map { LP($0, "%d day left", "%d days left") } ?? (onFree ? L(PlanCatalog.freePlan.summary) : statusMeta(w.billingStatus).label))
                        .font(Theme.text(16, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            if phase == "trial", !byHand, let daysLeft {
                let days = max(offer?.trial.days ?? 7, daysLeft)
                HStack(spacing: 6) {
                    ForEach(0..<days, id: \.self) { day in
                        Capsule().fill(day < days - daysLeft ? Theme.blue : Theme.surface).frame(height: 10)
                    }
                }
                .accessibilityHidden(true)
            }
            Text(sentence(w, phase)).font(Theme.text(16)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.wash(hue.color, 32), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Until when, and what happens then.
    private func sentence(_ w: ProviderWorkspace, _ phase: String) -> String {
        // The server keeps a phase up to 48 h past its date; one already past is left out.
        let until = WorkspaceAccess.until(w).flatMap { $0 > Date() ? $0 : nil }.map(WorkspaceAccess.day)
        switch phase {
        case "free": return L("No end date, and nothing to pay.")
        case "trial": return until.map { LF("Free until %@. Nothing is charged.", $0) } ?? L("Nothing is charged.")
        case "payment_retrying": return L("The last payment didn’t go through. Everything stays open while it is tried again.")
        case "cancel_pending": return until.map { LF("It ends on %@ and won’t renew. Nothing is deleted.", $0) } ?? L("It won’t renew. Nothing is deleted.")
        case "locked": return L("Paused. Nothing was deleted.")
        default: return until.map { LF("Everything is open. It renews on %@.", $0) } ?? L("Everything is open.")
        }
    }

    // MARK: What it holds, and what it costs

    private func usageCard(_ w: ProviderWorkspace) -> some View {
        let entry = PlanCatalog.entry(plan: w.plan)
        let seats = w.seatLimit ?? entry?.seats ?? 1
        let places = w.locationLimit ?? entry?.locations ?? 1
        let open = workspace.activeLocations.count
        let full = (seatsUsed ?? 0) >= seats && seats > 1
        return ListCard {
            VStack(alignment: .leading, spacing: 0) {
                let people = usage("users-round", .sky, L("People"), seatsUsed.map { LF("%1$d of %2$d", $0, seats) } ?? LP(seats, "%d person", "%d people"),
                                   detail: waitingPeople > 0 ? LP(waitingPeople, "%d person is paused", "%d people are paused") : full ? L("Every place is taken. Invitations count too.") : (invitations ?? 0) > 0 ? LP(invitations ?? 0, "%d invitation waiting", "%d invitations waiting") : nil,
                                   links: workspace.can(.staffView))
                if workspace.can(.staffView) { RouteLink(ProviderRoute.section(.staff)) { people }.buttonStyle(.plain) } else { people }
                RowDivider()
                usage("map-pin", .mint, L("Locations"), LF("%1$d of %2$d", max(1, open), places))
                if let storage = offer?.storage, let limit = storage.limitBytes {
                    RowDivider()
                    Button { PlanLimit.show(PlanLimitRefusal(code: "storage_limit_reached", limit: limit, current: storage.usedBytes)) } label: {
                        usage("folder", .butter, L("Files"), LF("%1$@ of %2$@", PlanLimitRefusal.bytes(storage.usedBytes), PlanLimitRefusal.bytes(limit)),
                              detail: storage.nearlyFull ? L("Almost full") : nil, links: true)
                    }
                    .buttonStyle(.plain)
                }
                if let cost = cost(w, entry) {
                    RowDivider()
                    usage("credit-card", .peach, cost.title, cost.value, detail: cost.detail)
                }
                if canManage, w.role == "owner", WorkspaceAccess.phase(w) == "trial", !byHand, !store {
                    RowDivider()
                    Button { sheet = .free } label: { usage("repeat", .grey, L("Continue on Free"), L("Nothing is deleted"), links: true) }.buttonStyle(.plain)
                }
            }
        }
    }

    private func usage(_ icon: String, _ hue: Hue, _ title: String, _ value: String, detail: String? = nil, links: Bool = false) -> some View {
        HStack(spacing: 14) {
            FormMark(icon, hue: hue, size: 44)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.brandHeading(17, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Text(value).font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
                if let detail { Text(detail).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkMuted) }
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if links { Glyph("chevron-right", size: 18).foregroundStyle(Theme.inkSoft) }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    private func cost(_ w: ProviderWorkspace, _ entry: PlanCatalogEntry?) -> (title: String, value: String, detail: String?)? {
        guard let entry, !byHand else { return nil }
        let cycle = PlanCycle(rawValue: billing?.billingCycle ?? "") ?? .monthly
        // What the web charges can differ from the list (an earlier price, add-ons): the next charge says it below.
        if onStripe { return (L("Paid on the web"), cycle == .annual ? L("Annual") : L("Monthly"), nil) }
        // A store writes its own price on its page; here it is the App Store's when it is the one paid.
        let shown = WorkspaceAccess.onGooglePlay(w) ? nil : offer?.product(entry.plan, cycle).flatMap { prices[$0.appleProductId] }
        let price = shown ?? PlanCatalog.usd(entry.price(cycle)) + " USD"
        let value = cycle == .annual ? LF("%@ a year", price) : LF("%@ a month", price)
        if WorkspaceAccess.phase(w) == "trial", !store { return (LF("To stay on %@", entry.name), value, nil) }
        if store { return (WorkspaceAccess.onGooglePlay(w) ? L("Paid on Google Play") : L("Paid in the App Store"), value, WorkspaceAccess.onGooglePlay(w) ? L("Change it or cancel it there, on the Android phone that bought it.") : nil) }
        return nil
    }

    // MARK: What to do next

    @ViewBuilder private func actions(_ w: ProviderWorkspace) -> some View {
        let phase = WorkspaceAccess.phase(w)
        if !canManage {
            Text(L("Only the workspace owner can change or cancel the plan. You can see everything here.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
        } else if onStripe, !byHand, phase != "locked" {
            PMButton(L("Manage plan on the web"), systemImage: "external-link", variant: .outline, fullWidth: true) { openWeb() }
        } else if WorkspaceAccess.onAppStore(w), phase != "locked" {
            FilledGrid(minimum: 260) {
                PMButton(L("Change plan"), systemImage: "repeat", fullWidth: true) { sheet = .plans }
                PMButton(L("Manage in the App Store"), systemImage: "smartphone", variant: .outline, fullWidth: true) { PlanPurchase.manage() }
            }
        } else if !store || phase == "locked" {
            PMButton(nextTitle(w, phase), systemImage: "sparkles", fullWidth: true) { sheet = .plans }
        }
    }

    private func nextTitle(_ w: ProviderWorkspace, _ phase: String) -> String {
        if let trial = offer?.trial, trial.eligible { return LF("Try a plan %d days free", trial.days) }
        if phase == "trial", !byHand, let name = WorkspaceAccess.planName(w.plan) { return LF("Stay on %@", name) }
        return L("Choose a plan")
    }

    private func includes(_ w: ProviderWorkspace) -> some View {
        let mine = PlanCatalog.entry(plan: w.plan)?.highlights ?? PlanCatalog.freePlan.highlights
        return ListCard {
            VStack(alignment: .leading, spacing: 14) {
                Text(L("What you have")).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                FilledGrid(minimum: 280, spacing: 10) {
                    ForEach(mine + PlanCatalog.everyPlanIncludes, id: \.self) { PlanPoints([L($0)], size: 15) }
                }
            }
            .padding(16)
        }
    }

    // MARK: Payment

    private func payment(_ w: ProviderWorkspace, _ status: CashPlanStatus) -> some View {
        let next = nextEvent(w)
        let paymentProblem = w.billingStatus == "grace_period" || w.billingStatus == "past_due"
        let cancellable = canManage && onStripe && !byHand && ["trialing", "active", "grace_period", "past_due"].contains(w.billingStatus ?? "")
        return ListCard {
            panelTitle("credit-card", L("Payment"), byHand ? L("Our team set this plan up for you. There is no card on file and nothing to pay here.") : onStripe ? L("Payments are handled by Stripe. PawMiaw never sees your card.") : nil)
            RowDivider()
            detailRow("sparkles", status.state.color, L("Status")) {
                StatusChip(text: status.label, state: status.state)
                rowDetail(status.meaning)
            }
            RowDivider()
            detailRow("calendar-clock", Theme.mango, next.label) {
                (Text(next.date.map { longDate($0) } ?? "—").font(Theme.text(16, weight: .bold))
                    + Text(next.date.map { " · \(relativeDays($0))" } ?? "").font(Theme.text(16, weight: .medium)).foregroundColor(Theme.inkSoft))
                    .foregroundStyle(Theme.inkStrong)
                if let charge = billing?.nextCharge {
                    Text(LF("%@ will be charged", cashMoney(charge.amount, charge.currency.uppercased()))).font(Theme.text(16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.inkStrong)
                }
                rowDetail(next.detail)
            }
            RowDivider()
            detailRow("circle-dollar-sign", Theme.aqua, byHand ? L("Set up by") : L("Billed through")) {
                rowValue(byHand ? L("The PawMiaw team") : "Stripe")
                rowDetail(byHand ? L("Not paid with a card. To change or end it, write to us.") : L("The card and cancelling are handled on Stripe’s secure page."))
            }
            if onStripe && !byHand {
                RowDivider()
                cardRow(paymentProblem: paymentProblem)
            }
            if let billingError, billing == nil {
                RowDivider()
                HStack(spacing: 12) {
                    Text(L("Could not load the receipts.")).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    Spacer(minLength: 8)
                    PMButton(L("Try again"), variant: .outline, size: .compact) { Task { await load() } }
                }
                .padding(16)
                .accessibilityHint(billingError)
            }
            if cancellable {
                footerStrip {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(w.billingStatus == "trialing" ? L("Not for you? Cancel before the trial ends and pay nothing.") : L("No longer need it? You keep access until the paid time ends."))
                            .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                        PMButton(w.billingStatus == "trialing" ? L("Cancel trial") : L("Cancel plan"), variant: .destructive, size: .compact, fullWidth: true) { openWeb() }
                    }
                }
            } else if byHand && canManage {
                footerStrip {
                    HStack(alignment: .top, spacing: 8) {
                        Glyph("mail", size: 16).padding(.top, 2)
                        (Text(L("To change or end this plan, write to")) + Text(" ") + Text(Self.supportEmail).fontWeight(.bold).foregroundColor(Theme.blue))
                    }
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                    .onTapGesture { if let url = URL(string: "mailto:\(Self.supportEmail)") { openURL(url) } }
                }
            } else if !canManage && w.billingProvider != nil {
                footerStrip {
                    HStack(alignment: .top, spacing: 8) {
                        Glyph("lock", size: 16).padding(.top, 2)
                        Text(onStripe ? L("Only the workspace owner can change the plan, update the card or cancel. You can see everything here.") : L("Only the workspace owner can change or cancel the plan. You can see everything here."))
                    }
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                }
            }
        }
    }

    private static let supportEmail = "contact@pawmiaw.com"

    private func cardRow(paymentProblem: Bool) -> some View {
        let card = billing?.card
        let expiry = card?.expMonth.flatMap { month in card?.expYear.map { String(format: "%02d/%02d", month, $0 % 100) } }
        let expired = card?.expMonth.flatMap { month in card?.expYear.map { year in (DateText.calendar.date(from: DateComponents(year: year, month: month + 1, day: 1)) ?? .distantFuture) <= Date() } } ?? false
        let name = card?.last4.map { last4 in [card?.brand.map { $0.capitalized }, "···· \(last4)"].compactMap { $0 }.joined(separator: " ") }
        return detailRow("credit-card", Theme.lime, L("Payment method"), action: {
            if canManage {
                PMButton(L("Update card"), systemImage: "credit-card", variant: paymentProblem ? .primary : .outline, size: .compact) { openWeb() }
            }
        }) {
            (Text(name ?? L("Card saved in Stripe")).font(Theme.text(16, weight: .bold))
                + Text(name != nil ? expiry.map { " · " + (expired ? LF("Expired %@", $0) : LF("Expires %@", $0)) } ?? "" : "").font(Theme.text(16, weight: .medium)).foregroundColor(expired ? Theme.destructive : Theme.inkSoft))
                .foregroundStyle(Theme.inkStrong)
            rowDetail(paymentProblem ? L("The last charge failed on this card.") : expired ? L("This card has expired. Update it before the next charge.") : L("The card Stripe charges for each renewal."))
        }
    }

    // MARK: Receipts

    private var receipts: some View {
        ListCard {
            panelTitle("receipt-text", L("Receipts"), L("What PawMiaw has charged for this plan. Open one or download it as a PDF."), accent: Hue.sky.color)
            RowDivider()
            if let billing {
                if billing.receipts.isEmpty {
                    Text(billing.reachable ? L("No receipts yet. The first one arrives with the first charge.") : L("Stripe did not answer just now, so the receipts can’t be shown. Try again in a moment."))
                        .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                        .padding(.horizontal, 16).padding(.vertical, 24)
                } else {
                    ForEach(Array(billing.receipts.enumerated()), id: \.element.id) { index, receipt in
                        if index > 0 { RowDivider() }
                        receiptRow(receipt)
                    }
                    footerStrip {
                        Text(LP(billing.receipts.count, "%d receipt", "%d receipts, the most recent first") + (billing.reachable ? "" : " · " + L("Stripe did not answer everything; some may be missing.")))
                            .font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                    }
                }
            } else if billingError != nil {
                HStack(spacing: 12) {
                    Text(L("Could not load the receipts.")).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    Spacer(minLength: 8)
                    PMButton(L("Try again"), variant: .outline, size: .compact) { Task { await load() } }
                }
                .padding(.horizontal, 16).padding(.vertical, 20)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
            }
        }
    }

    private func receiptRow(_ receipt: CashBillingSummary.Receipt) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(longDate(receipt.date)).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    Text(receipt.number ?? L("Receipt")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).lineLimit(1)
                }
                Spacer(minLength: 8)
                VStack(alignment: .trailing, spacing: 6) {
                    Text(cashMoney(receipt.amount, receipt.currency.uppercased())).font(Theme.text(16, weight: .bold)).monospacedDigit().foregroundStyle(Theme.inkStrong)
                    StatusChip(text: receiptStatus(receipt.status), state: receiptState(receipt.status))
                }
            }
            HStack(spacing: 8) {
                if let url = receipt.url.flatMap(URL.init(string:)) {
                    PMButton(receipt.status == "open" ? L("Pay") : L("Open@link"), systemImage: "external-link", variant: receipt.status == "open" ? .primary : .outline, size: .compact, fullWidth: true) { openURL(url) }
                }
                if let pdf = receipt.pdfUrl.flatMap(URL.init(string:)) {
                    PMButton(L("PDF"), systemImage: "download", variant: .outline, size: .compact, fullWidth: true) { openURL(pdf) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    // MARK: Workspaces

    private func workspacesList(_ w: ProviderWorkspace) -> some View {
        ListCard {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Your workspaces")).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                    Text(L("Each one has its own plan. Switching changes which one opens on this device.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                }
                Spacer(minLength: 8)
                Text("\(workspace.workspaces.count)").font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.onBlue)
                    .padding(.horizontal, 8).frame(minWidth: 28, minHeight: 28)
                    .background(Theme.blue, in: Capsule())
            }
            .padding(16)
            ForEach(workspace.workspaces) { entry in
                RowDivider()
                let entryStatus = statusMeta(entry.billingStatus)
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text(String(entry.name.trimmingCharacters(in: .whitespaces).prefix(1)).uppercased())
                            .font(.brandHeading(18)).foregroundStyle(Theme.inkOnBright)
                            .frame(width: 40, height: 40)
                            .background(Theme.wash(hue(entry.plan).color, 55), in: Circle())
                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.name).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
                            Text("\(WorkspaceRole.label(entry.role)) · \(WorkspaceAccess.planName(entry.plan) ?? L("No plan yet"))").font(Theme.text(14)).foregroundStyle(Theme.inkSoft).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        StatusChip(text: entryStatus.label, state: entryStatus.state)
                    }
                    if entry.clinicId == w.clinicId {
                        HStack(spacing: 6) {
                            Glyph("check", size: 16)
                            Text(L("Open now"))
                        }
                        .font(Theme.text(14, weight: .bold))
                        .foregroundStyle(Theme.blue)
                        .frame(height: 40)
                    } else {
                        PMButton(L("Switch to it"), systemImage: "repeat", variant: .outline, size: .compact, isWorking: switching == entry.clinicId) {
                            leaveTeamEditor {
                                switching = entry.clinicId
                                Task { await workspace.choose(entry); switching = nil }
                            }
                        }
                        .disabled(switching != nil)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
        }
    }

    // MARK: Pieces of the cards

    /// A card's title (web `PanelTitle`): a 40 badge, the title in Fredoka 20, one line.
    private func panelTitle(_ icon: String, _ title: String, _ hint: String?, accent: Color = Theme.aqua) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconBadge(icon: icon, accent: accent, size: 40, iconSize: 20, ink: .strong)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                if let hint { Text(hint).font(Theme.text(14)).foregroundStyle(Theme.inkSoft) }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }

    /// One fact about billing (web `DetailRow`): a 32 badge, the label as an eyebrow, the value; the action under it.
    private func detailRow<Action: View, Content: View>(_ icon: String, _ accent: Color, _ label: String, @ViewBuilder action: () -> Action, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(icon: icon, accent: accent, size: 32, iconSize: 16, ink: .strong)
                VStack(alignment: .leading, spacing: 4) {
                    Text(label.uppercased()).font(.brandText(10.9, weight: .heavy)).tracking(1.31).foregroundStyle(Theme.inkSoft)
                    content()
                }
                Spacer(minLength: 0)
            }
            if Action.self != EmptyView.self { action() }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }

    private func detailRow<Content: View>(_ icon: String, _ accent: Color, _ label: String, @ViewBuilder content: () -> Content) -> some View {
        detailRow(icon, accent, label, action: { EmptyView() }, content: content)
    }

    private func rowValue(_ text: String) -> some View {
        Text(text).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong)
    }

    private func rowDetail(_ text: String) -> some View {
        Text(text).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
    }

    /// The muted strip at a card's foot (web: the cancel row, the receipts count).
    private func footerStrip<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(spacing: 0) {
            RowDivider()
            content()
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.surfaceMuted)
        }
    }

    // MARK: Words

    private func statusMeta(_ status: String?) -> CashPlanStatus {
        switch status {
        case "free": CashPlanStatus(label: L("Free@plan"), state: .done, short: L("No charges"), meaning: L("Everything is open, with no end date. Nothing is charged."))
        case "trialing": CashPlanStatus(label: L("Free trial"), state: .upcoming, short: L("Nothing charged yet"), meaning: L("Everything is open. Nothing has been charged yet."))
        case "active": CashPlanStatus(label: L("Active"), state: .done, short: L("Renews on its own"), meaning: L("Everything is open and the plan renews on its own."))
        case "grace_period": CashPlanStatus(label: L("Payment issue"), state: .waiting, short: L("The card needs updating"), meaning: L("The last charge failed. The workspace stays open while it is retried."))
        case "past_due": CashPlanStatus(label: L("Payment failed"), state: .problem, short: L("The card needs updating"), meaning: L("The last charge failed. Update the card to keep the workspace open."))
        case "canceled": CashPlanStatus(label: L("Canceled@plan"), state: .closed, short: L("Won’t renew"), meaning: L("It will not renew. The team keeps access until the paid time ends."))
        case "expired": CashPlanStatus(label: L("Ended"), state: .closed, short: L("Choose a plan to reopen"), meaning: L("The plan ended. Choose one again to reopen the workspace."))
        default: CashPlanStatus(label: L("No plan"), state: .closed, short: L("Choose a plan to start"), meaning: L("Choose a plan to open the provider tools."))
        }
    }

    private func nextEvent(_ w: ProviderWorkspace) -> (label: String, date: String?, detail: String) {
        switch w.billingStatus {
        case "trialing":
            byHand ? (L("Free days end"), w.trialEndsAt ?? w.currentPeriodEndsAt, L("Nothing is charged. After this day the workspace closes until a plan is chosen; nothing is deleted."))
                : (L("First charge"), w.trialEndsAt ?? w.currentPeriodEndsAt, w.billingHasPaymentMethod == false ? L("There is no card, so nothing is charged when the free days end.") : L("When the free days end, Stripe charges the card you added."))
        case "active": (L("Renews"), w.currentPeriodEndsAt, L("The plan renews and is charged on this day."))
        case "grace_period", "past_due": (L("Payment due"), w.currentPeriodEndsAt, L("Update the card so the next retry goes through."))
        case "canceled": (L("Access ends"), w.currentPeriodEndsAt, L("No more charges. The team can use the workspace until this day."))
        case "expired": (L("Ended"), w.currentPeriodEndsAt, L("The workspace is closed until a plan is chosen again."))
        default: (L("Next charge"), nil, L("Starts when a plan is chosen."))
        }
    }

    /// "9 de octubre de 2026".
    private func longDate(_ iso: String?) -> String {
        guard let date = DateText.parse(iso) else { return "—" }
        let f = DateFormatter(); f.locale = .app; f.dateStyle = .long; f.timeStyle = .none
        return f.string(from: date)
    }

    /// "en 14 días", "mañana", "hace 3 días".
    private func relativeDays(_ iso: String?) -> String {
        guard let date = DateText.parse(iso) else { return "" }
        let calendar = Calendar.current
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: Date()), to: calendar.startOfDay(for: date)).day ?? 0
        let f = RelativeDateTimeFormatter(); f.locale = .app; f.dateTimeStyle = .named; f.unitsStyle = .full
        return f.localizedString(from: DateComponents(day: days))
    }

    private func receiptStatus(_ status: String) -> String {
        switch status {
        case "paid": L("Paid@status")
        case "open": L("To pay")
        case "void": L("Voided")
        case "uncollectible": L("Not collected")
        case "draft": L("Draft")
        default: status
        }
    }

    private func receiptState(_ status: String) -> ProviderState {
        switch status {
        case "paid": .done
        case "open": .waiting
        case "uncollectible": .problem
        case "draft": .upcoming
        default: .closed
        }
    }

    /// The notice when the plan needs someone, read from the server's `access` (WorkspaceAccess).
    private func notice(_ w: ProviderWorkspace) -> (tone: NoticeCard.Tone, title: String, body: String, action: String?, payNow: Bool)? {
        let until = WorkspaceAccess.until(w)
        let words = WorkspaceAccess.lockedWords(w)
        switch WorkspaceAccess.phase(w) {
        case "locked":
            switch WorkspaceAccess.reason(w) {
            case "never_paid":
                return (.info, L("This workspace has no plan yet"), canManage ? words.text : L("The workspace owner needs to choose a plan before the team can use the provider tools."), L("Choose a plan"), false)
            case "payment_failed":
                let pays = onStripe && WorkspaceAccess.mayPayNow(w)
                return (.problem, words.title, canManage ? words.text : L("The business is paused until the workspace owner pays the plan. Nothing was deleted."),
                        pays ? L("Update card and pay") : onStripe ? L("Review plan") : L("Choose a plan"), pays)
            default:
                return (.warning, words.title, canManage ? words.text : L("Nothing was deleted. The workspace owner can choose a plan again to reopen the workspace for your team."), L("Choose a plan"), false)
            }
        case "payment_retrying":
            let by = until.map { " " + LF("If it isn’t paid by %@, the workspace pauses.", WorkspaceAccess.day($0)) } ?? ""
            return (.warning, L("The last payment didn’t go through"), (store ? LF("Update how you pay in %@ so your team keeps access.", WorkspaceAccess.storeName(w)) : canManage ? L("The workspace stays open while Stripe tries again. Update the card so your team keeps access.") : L("The workspace stays open while Stripe tries again. Ask the workspace owner to update the card.")) + by,
                    onStripe ? (WorkspaceAccess.mayPayNow(w) ? L("Update card and pay") : L("Review plan")) : WorkspaceAccess.onAppStore(w) ? L("Open the App Store") : nil, onStripe && WorkspaceAccess.mayPayNow(w))
        case "cancel_pending":
            return (.warning, until.map { LF("Your plan ends on %@", WorkspaceAccess.day($0)) } ?? L("This plan has ended"),
                    canManage ? L("Everything stays open until then, and nothing is deleted. Changed your mind? Keep your plan and it renews as before.") : L("Everything stays open until then, and nothing is deleted. Only the workspace owner can keep the plan."),
                    onStripe || WorkspaceAccess.onAppStore(w) ? L("Keep my plan") : nil, false)
        default:
            return nil
        }
    }
}

/// A plan state's words and colour (web `statusMeta`).
private struct CashPlanStatus {
    let label: String
    let state: ProviderState
    let short: String
    let meaning: String
}
