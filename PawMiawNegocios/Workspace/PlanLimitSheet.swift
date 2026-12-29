//
//  PlanLimitSheet.swift
//  PawMiawNegocios
//
//  "Your plan is full": the one sheet every plan-limit refusal opens (the Free plan
//  and the plans' new limits; paw-miaw-backend src/lib/provider-free-plan.ts,
//  provider-plans.ts `locationGate`, provider-workspaces.ts seats, provider-olfato.ts).
//
//      seat_limit_reached        inviting, reactivating a suspended person
//      location_plan_required    adding or reactivating a location past the plan
//      location_limit_reached
//      storage_limit_reached     any upload of a Free business past its storage
//      olfato_plan_required      Olfato AI on Free
//      olfato_plan_quota         Free's Olfato questions this month are used
//
//  Whoever manages the plan sees the plans with room for it and starts the free days, or buys
//  one, right there; anyone else reads who to ask and "OK".
//
//  It is shown from its own window (as the toast is), so it opens over whatever sheet
//  refused: `PlanLimit.show(error)` from anywhere. A storage refusal opens it on its own
//  (API.data), since every upload can meet it; the other codes are opened by their screens.
//

import SwiftUI
import UIKit

/// One refusal of the plan's limits, as the server sent it.
struct PlanLimitRefusal: Identifiable, Equatable {
    static let codes: Set<String> = [
        "seat_limit_reached", "location_plan_required", "location_limit_reached",
        "storage_limit_reached", "olfato_plan_required", "olfato_plan_quota",
    ]

    let id = UUID()
    let code: String
    /// The business's plan (`free`, `basic`, `pro`, `enterprise`): the refusal's, else the workspace's.
    var plan: String?
    /// Seats or locations the plan holds; for storage, its bytes; for Olfato, the questions a month.
    var limit: Double?
    /// Storage: the bytes in use.
    var current: Double?
    /// Olfato: questions asked this month.
    var used: Int?
    /// Olfato: when this month's questions start again.
    var resetsAt: String?
    /// Locations: `pro` when the next step is Business.
    var requiredPlan: String?
    /// Locations: past the self-serve maximum, Enterprise is a quote.
    var talkToSales: Bool = false
    /// A business the person doesn't run (accepting an invitation to it): never the plans, only who to ask.
    var notYours: Bool = false

    init(code: String, plan: String? = nil, limit: Double? = nil, current: Double? = nil, used: Int? = nil,
         resetsAt: String? = nil, requiredPlan: String? = nil, talkToSales: Bool = false) {
        self.code = code
        self.plan = plan ?? Workspace.shared.current?.plan
        self.limit = limit
        self.current = current
        self.used = used
        self.resetsAt = resetsAt
        self.requiredPlan = requiredPlan
        self.talkToSales = talkToSales
    }

    /// From a refusal's code and body; nil for any other code.
    init?(code: String?, data: [String: JSONValue]) {
        guard let code, Self.codes.contains(code) else { return nil }
        self.init(code: code, plan: data["plan"]?.string, limit: data["limit"]?.double, current: data["current"]?.double,
                  used: data["used"]?.int, resetsAt: data["resetsAt"]?.string, requiredPlan: data["requiredPlan"]?.string,
                  talkToSales: data["talkToSales"]?.bool ?? false)
    }

    /// From a failed request; nil when it isn't a plan-limit refusal.
    init?(_ error: Error) {
        guard let api = error as? APIError else { return nil }
        self.init(code: api.code, data: api.body?.object ?? [:])
    }

    static func == (a: PlanLimitRefusal, b: PlanLimitRefusal) -> Bool { a.id == b.id }

    private var onFree: Bool { plan == "free" }

    var icon: String {
        switch code {
        case "seat_limit_reached": "users-round"
        case "location_plan_required", "location_limit_reached": "map-pin"
        case "storage_limit_reached": "folder"
        default: "sparkles"
        }
    }

    var title: String {
        switch code {
        case "seat_limit_reached": L("Your plan is full")
        case "location_plan_required", "location_limit_reached": L("Your plan has no room for another location")
        case "storage_limit_reached": L("Your storage is full")
        case "olfato_plan_quota": L("You've used this month's questions")
        default: L("Olfato AI comes with a paid plan")
        }
    }

    var message: String {
        switch code {
        case "seat_limit_reached":
            if onFree { return L("The Free plan is for one person. Choose a plan to bring your team in: Starter has room for 3, Business for 10.") }
            let seats = limit.map { Int($0) } ?? Workspace.shared.current?.seatLimit ?? 1
            // Someone on the team may not know the number.
            if seats <= 1 { return L("Every place on the plan is taken.") }
            return LF("Your plan includes %d users. Move to a bigger plan to add someone.", seats)
        case "location_plan_required", "location_limit_reached":
            return Self.locationWords(code: code, plan: plan, limit: limit.map { Int($0) }, requiredPlan: requiredPlan, talkToSales: talkToSales)
        case "storage_limit_reached":
            return LF("The Free plan holds %1$@ of files and you're using %2$@. Choose a plan to keep adding photos and documents; nothing you have is deleted.",
                      Self.bytes(limit ?? 1_073_741_824), Self.bytes(current ?? limit ?? 1_073_741_824))
        case "olfato_plan_quota":
            let date = DateText.parse(resetsAt).map(WorkspaceAccess.day) ?? "—"
            return LF("The Free plan includes %1$d Olfato AI questions a month. They start again on %2$@, or choose a plan for Olfato without this limit.", limit.map { Int($0) } ?? used ?? 0, date)
        default:
            return L("Ask about your patients, your schedule and your business, with the sources it used. Choose a plan to turn it on.")
        }
    }

    /// The app's words for a location past the plan (the location pages say the same).
    static func locationWords(code: String?, plan: String?, limit: Int?, requiredPlan: String?, talkToSales: Bool) -> String {
        if plan == "free" { return L("The Free plan has one location. Move to Business to add another.") }
        if code == "location_plan_required" {
            return requiredPlan == "pro" ? L("Another location needs the Business plan.") : L("Move to a bigger plan to add another location.")
        }
        return talkToSales
            ? LF("Your plan holds %d active locations. For more, talk to us about Enterprise.", limit ?? 1)
            : LF("Your plan holds %d active locations. Move to a bigger plan to add another.", limit ?? 1)
    }

    /// A quote, or anything the plans don't answer: our team's email.
    @MainActor static func writeToUs(_ openURL: OpenURLAction) {
        let subject = L("A bigger plan for my business").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        if let url = URL(string: "mailto:contact@pawmiaw.com?subject=\(subject)") { openURL(url) }
    }

    /// "1 GB", "1.5 GB", "820 MB": storage as the plan counts it (binary units), without crumbs.
    static func bytes(_ value: Double) -> String {
        let mb = max(0, value) / 1_048_576
        if mb >= 1000 { return (mb / 1024).formatted(.number.precision(.fractionLength(0...1)).locale(.app)) + " GB" }
        return (value > 0 ? max(1, mb.rounded()) : 0).formatted(.number.precision(.fractionLength(0)).locale(.app)) + " MB"
    }
}

/// Opens the sheet: `PlanLimit.show(error)` from anywhere, over any sheet.
@MainActor
enum PlanLimit {
    /// A plan-limit refusal (any of `PlanLimitRefusal.codes`).
    static func isPlanLimit(_ error: Error) -> Bool { PlanLimitRefusal(error) != nil }

    /// Opens the sheet for a plan-limit refusal; false (nothing shown) for any other error.
    @discardableResult
    static func show(_ error: Error) -> Bool {
        guard let refusal = PlanLimitRefusal(error) else { return false }
        show(refusal)
        return true
    }

    static func show(_ refusal: PlanLimitRefusal) {
        PlanLimitCenter.shared.show(refusal)
    }

    /// Opened by `API.data` itself (every upload can meet it): its screen's toast stays quiet.
    static func opensOnItsOwn(_ error: Error) -> Bool {
        (error as? APIError)?.code == "storage_limit_reached"
    }
}

@MainActor
final class PlanLimitCenter: ObservableObject {
    static let shared = PlanLimitCenter()
    @Published var current: PlanLimitRefusal?
    private var lastShown: (code: String, at: Date)?

    func show(_ refusal: PlanLimitRefusal) {
        // One at a time, and the same refusal twice in a row (two uploads) opens it once.
        guard current == nil else { return }
        if let last = lastShown, last.code == refusal.code, Date().timeIntervalSince(last.at) < 2 { return }
        lastShown = (refusal.code, Date())
        current = refusal
    }
}

/// The sheet: what ran out, the plans that fix it with one picked, and the way on. Someone who
/// still has their free days starts them right here; anyone else buys the plan picked. A person
/// who doesn't manage the plan reads who to ask.
struct PlanLimitSheet: View {
    let refusal: PlanLimitRefusal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @EnvironmentObject private var store: Workspace
    @State private var ownerName: String?
    @State private var offer: PlanOffer?
    @State private var prices: [String: String] = [:]
    @State private var chosen: String?
    @State private var working = false
    @State private var showsPlans = false
    @State private var done: PlanDonePage.Kind?

    private var manages: Bool { !refusal.notYours && (store.current.map(WorkspaceAccess.managesPlan) ?? false) }
    /// Past the self-serve maximum: a quote from our team, whoever asks.
    private var sales: Bool { (refusal.talkToSales && refusal.code == "location_limit_reached") || (manages && picks.isEmpty) }
    private var trial: PlanOffer.Trial? { offer?.trial.eligible == true ? offer?.trial : nil }
    private var closed: Bool { offer != nil && trial == nil && offer?.payments.appStore == nil }
    private var forLocations: Bool { refusal.code.hasPrefix("location") }
    private var forOlfato: Bool { refusal.code.hasPrefix("olfato") }

    /// The plans with room for it (two at most: the next one and the one after).
    private var picks: [PlanCatalogEntry] { Array(PlanCatalog.bigger(than: refusal.plan, locations: forLocations).prefix(2)) }
    private var plan: PlanCatalogEntry? { picks.first { $0.key == chosen } ?? picks.first { $0.key == PlanCatalog.featuredKey } ?? picks.first }

    var body: some View {
        Group {
            if let done {
                PlanDonePage(kind: done) { finish() }
            } else if showsPlans {
                OnboardPlansScreen(workspace: store.current, picks: PlanCatalog.featuredKey) { _ in dismiss() }
            } else if refusal.code == "storage_limit_reached" {
                PlanStoragePage(refusal: refusal, storage: offer?.storage, manages: manages, askWho: askWho,
                                onMore: { withAnimation { showsPlans = true } }, onClose: { dismiss() })
            } else {
                page
            }
        }
        .task { await load() }
        .onDisappear { if done != nil { Task { await store.refresh(); announceDataChanged() } } }
    }

    private var page: some View {
        PlanHeroPage(art: forOlfato ? .vet : .crew, hue: forOlfato ? .sky : forLocations ? .mint : .lavender, title: title, message: message,
                     primaryTitle: button, isWorking: working,
                     primaryHint: manages && !sales && closed ? L("Plans can’t be bought in the app yet. We’re finishing it.") : nil, note: note,
                     linkTitle: manages || sales ? L("Not now") : nil, onLink: { dismiss() }, onPrimary: go) {
            if forOlfato {
                VStack(alignment: .leading, spacing: 18) {
                    PlanStep(icon: "file-text", hue: .lavender, title: L("Sums up a patient"), detail: L("The whole history in a few lines."))
                    PlanStep(icon: "calendar-plus", hue: .mint, title: L("Knows your day"), detail: L("Ask who comes next, or who is late."))
                    PlanStep(icon: "badge-check", hue: .butter, title: L("Shows its sources"), detail: L("You always see where it comes from."))
                }
            } else if manages, !sales {
                VStack(spacing: 12) {
                    ForEach(picks) { entry in
                        PlanTile(icon: entry.icon, hue: entry.hue, title: entry.name,
                                 detail: forLocations ? LP(entry.locations, "Room for %d location", "Room for %d locations") : LF("Room for %d people", entry.seats),
                                 price: price(entry), unit: L("a month@price"), on: plan == entry) { chosen = entry.key }
                    }
                }
            }
            if !manages, !sales { Text(askWho).font(Theme.text(16, weight: .semibold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private var title: String {
        guard manages, !sales else { return refusal.title }
        switch refusal.code {
        case "seat_limit_reached": return refusal.plan == "free" ? L("Bring your team in") : L("Your team is growing")
        case "location_plan_required", "location_limit_reached": return L("Open another location")
        case "olfato_plan_quota": return refusal.title
        default: return L("Meet Olfato AI")
        }
    }

    private var message: String {
        guard manages, !sales else { return refusal.message }
        switch refusal.code {
        case "seat_limit_reached":
            return refusal.plan == "free" ? L("Free is for one person.") : LF("Your plan is for %d people and it is full.", refusal.limit.map { Int($0) } ?? store.current?.seatLimit ?? 1)
        case "location_plan_required", "location_limit_reached":
            return LP(refusal.limit.map { Int($0) } ?? store.current?.locationLimit ?? 1, "Your plan has %d location.", "Your plan has %d locations.")
        case "olfato_plan_quota": return refusal.message
        default: return L("Your helper, on every paid plan.")
        }
    }

    private var button: String {
        if sales { return L("Write to us") }
        guard manages else { return L("OK@planLimit") }
        if let trial { return forOlfato ? LF("Try it %d days free", trial.days) : LF("Start %d days free", trial.days) }
        return forOlfato ? L("See the plans") : LF("Choose %@", plan?.name ?? "")
    }

    private var note: String? {
        guard manages, !sales, offer != nil, !closed else { return nil }
        if let trial { return LF("%d days free. No card.", trial.days) }
        guard !forOlfato, let plan else { return nil }
        return LF("%@. It renews on its own until you cancel it in the App Store.", LF("%@ a month", price(plan)))
    }

    private var askWho: String { ownerName.map { LF("Ask %@ to choose a plan.", $0) } ?? L("Ask the owner to choose a plan.") }

    private func price(_ entry: PlanCatalogEntry) -> String {
        offer?.product(entry.plan, .monthly).flatMap { prices[$0.appleProductId] } ?? PlanCatalog.usd(entry.monthly)
    }

    private func go() {
        if sales { PlanLimitRefusal.writeToUs(openURL); dismiss(); return }
        guard manages else { dismiss(); return }
        guard let offer, let plan else { withAnimation { showsPlans = true }; return }
        if forOlfato, trial == nil { withAnimation { showsPlans = true }; return }
        working = true
        Task {
            defer { working = false }
            do {
                if let trial {
                    let started = try await PlanOffer.startTrial(plan: plan.plan)
                    withAnimation { done = .trial(plan: plan.plan, ends: DateText.parse(started.trialEndsAt), days: trial.days) }
                } else {
                    switch try await PlanPurchase.buy(plan: plan.plan, cycle: .monthly, offer: offer) {
                    case .bought: withAnimation { done = .bought(plan: plan.plan) }
                    case .settling: Toast.show(L("The App Store has your payment. Your plan opens in a moment.")); dismiss()
                    case .waiting: Toast.show(L("Someone has to approve this purchase. Your plan opens as soon as they do.")); dismiss()
                    case .cancelled: break
                    }
                }
            } catch is CancellationError {} catch {
                Toast.error(error)
                if let read = try? await PlanOffer.read() { self.offer = read }
            }
        }
    }

    private func finish() {
        Task {
            await store.refresh()
            announceDataChanged()
            done = nil
            dismiss()
        }
    }

    /// What can be offered; or, for the team, the owner's name when they may read it.
    private func load() async {
        if manages || refusal.code == "storage_limit_reached" {
            offer = PlanOffer.known()
            if let read = try? await PlanOffer.read() { offer = read; prices = await PlanPurchase.prices(read) }
        }
        guard !manages, !refusal.notYours, let clinicId = store.current?.clinicId else { return }
        let members: [TeamMember]? = try? await API.get("/provider-workspaces/\(clinicId)/members")
        ownerName = members?.first(where: { $0.roleKey == "owner" })?.shownName
    }
}

/// "Files": how much of the Free plan's room is used, by what, and the way to more.
private struct PlanStoragePage: View {
    let refusal: PlanLimitRefusal
    let storage: PlanOffer.Storage?
    let manages: Bool
    let askWho: String
    let onMore: () -> Void
    let onClose: () -> Void

    private var limit: Double { storage?.limitBytes ?? refusal.limit ?? 1_073_741_824 }
    private var used: Double { storage?.usedBytes ?? refusal.current ?? limit }
    private var full: Bool { used >= limit * 0.99 }

    var body: some View {
        ProviderModal(title: L("Files"), primaryTitle: manages ? L("Get more space") : L("OK@planLimit"), cancelTitle: L("Close"), onCancel: onClose,
                      onPrimary: manages ? onMore : onClose) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 14) {
                    FormMark("folder", hue: .butter, size: 48)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(LF("%1$@ of %2$@", PlanLimitRefusal.bytes(used), PlanLimitRefusal.bytes(limit))).font(.brandHeading(22, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                        Text(full ? L("There is no room for another file") : L("You have a little room left")).font(Theme.text(15)).foregroundStyle(Theme.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                ProgressBar(value: used / max(1, limit), height: 12, track: Theme.surface, fill: Theme.mango)
                Text(L("Nothing you have is deleted when it fills up.")).font(Theme.text(14)).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.wash(Theme.mango, 24), in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            if let photos = storage?.photoBytes, let documents = storage?.documentBytes {
                FilledGrid(minimum: 280, fills: true) {
                    part("image", .peach, L("Photos"), photos)
                    part("file-text", .sky, L("Documents"), documents)
                }
            }
            if manages {
                Text(L("Every paid plan has room for all your files.")).font(Theme.text(15)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            } else {
                Text(askWho).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func part(_ icon: String, _ hue: Hue, _ title: String, _ bytes: Double) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        return HStack(spacing: 14) {
            FormMark(icon, hue: hue, size: 44)
            Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
            Spacer(minLength: 8)
            Text(PlanLimitRefusal.bytes(bytes)).font(.brandHeading(17, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Its window

/// Lets touches through where nothing is shown (as the toast's window).
private final class PlanLimitWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit == rootViewController?.view ? nil : hit
    }
}

private struct PlanLimitHostView: View {
    @ObservedObject var center = PlanLimitCenter.shared
    @ObservedObject var localization = LocalizationManager.shared
    @AppStorage("pawmiaw.negocios.theme") private var theme = "light"

    var body: some View {
        Color.clear
            .sheet(item: $center.current) { refusal in
                PlanLimitSheet(refusal: refusal)
                    .environmentObject(Workspace.shared)
                    .environmentObject(localization)
                    .environment(\.locale, localization.locale)
                    .tint(Theme.blue)
                    .preferredColorScheme(theme == "dark" ? .dark : .light)
            }
    }
}

private struct PlanLimitHost: ViewModifier {
    @State private var window: UIWindow?

    func body(content: Content) -> some View {
        content.onAppear {
            guard window == nil, let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let host = UIHostingController(rootView: PlanLimitHostView())
            host.view.backgroundColor = .clear
            let overlay = PlanLimitWindow(windowScene: scene)
            overlay.rootViewController = host
            // Above the app's sheets, under the toast.
            overlay.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 1)
            overlay.isHidden = false
            window = overlay
            #if DEBUG
            // A design review opens one directly.
            if let code = ProcessInfo.processInfo.environment["PAWMIAW_DEBUG_PLAN_LIMIT"], PlanLimitRefusal.codes.contains(code) {
                Task { try? await Task.sleep(for: .seconds(4)); PlanLimit.show(PlanLimitRefusal(code: code)) }
            }
            #endif
        }
    }
}

extension View {
    /// Hosts the plan-limit sheet over everything (the root view, beside `.toastHost()`).
    func planLimitHost() -> some View { modifier(PlanLimitHost()) }
}
