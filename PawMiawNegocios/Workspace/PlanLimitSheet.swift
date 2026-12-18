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
//  Whoever manages the plan gets "See plans" (the web's Subscription page, where plans are
//  bought for now: PlanPurchase) beside "Not now"; anyone else reads who to ask and "OK".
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
    /// A business the person doesn't run (accepting an invitation to it): never "See plans", only who to ask.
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
            return LF("Your plan includes %d users. Move to a bigger plan, or add users from Subscription.", seats)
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
            return requiredPlan == "pro" ? L("Another location needs the Business plan.") : L("Add an extra location to your plan in Subscription.")
        }
        return talkToSales
            ? LF("Your plan holds %d active locations. For more, talk to us about Enterprise.", limit ?? 1)
            : LF("Your plan holds %d active locations. Add an extra location in Subscription.", limit ?? 1)
    }

    /// "1 GB", "512 MB": storage as the plan counts it (binary units).
    static func bytes(_ value: Double) -> String {
        let f = ByteCountFormatter()
        f.countStyle = .binary
        f.allowedUnits = [.useMB, .useGB, .useTB]
        return f.string(fromByteCount: Int64(max(0, value)))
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

/// The sheet (built on `ProviderModal`): the refusal's title and words, "See plans" and
/// "Not now" for whoever manages the plan, who to ask and "OK" for anyone else.
struct PlanLimitSheet: View {
    let refusal: PlanLimitRefusal
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var ownerName: String?

    private var workspace: ProviderWorkspace? { Workspace.shared.current }
    private var manages: Bool { !refusal.notYours && (workspace.map(WorkspaceAccess.managesPlan) ?? false) }
    /// Past the self-serve maximum: a quote from our team, whoever asks.
    private var sales: Bool { refusal.talkToSales && refusal.code == "location_limit_reached" }
    private var acts: Bool { manages || sales }

    var body: some View {
        ProviderModal(title: refusal.title, subtitle: acts ? refusal.message : nil, systemImage: refusal.icon, accent: .butter,
                      primaryTitle: acts ? (sales ? L("Talk to us") : L("See plans")) : nil,
                      cancelTitle: acts ? L("Not now") : L("OK@planLimit"),
                      primaryIcon: sales ? "mail" : "sparkles",
                      showsBody: !acts,
                      onPrimary: acts ? { go() } : nil) {
            VStack(alignment: .leading, spacing: 10) {
                Text(refusal.message).font(Theme.text(15)).foregroundStyle(Theme.inkStrong)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ownerName.map { LF("Ask %@ to choose a plan.", $0) } ?? L("Ask the owner to choose a plan."))
                    .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .modifier(PlanLimitDetent(fits: acts))
        .task { await loadOwner() }
    }

    private func go() {
        if sales {
            let subject = L("PawMiaw Enterprise").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            if let url = URL(string: "mailto:contact@pawmiaw.com?subject=\(subject)") { openURL(url) }
        } else {
            // Plans are bought on the web for now (PlanPurchase): its Subscription page.
            openURL(WorkspaceAccess.billingURL)
        }
        dismiss()
    }

    /// The owner's name, when the person may read the team; else "the owner".
    private func loadOwner() async {
        guard !acts, !refusal.notYours, let clinicId = workspace?.clinicId else { return }
        let members: [TeamMember]? = try? await API.get("/provider-workspaces/\(clinicId)/members")
        ownerName = members?.first(where: { $0.roleKey == "owner" })?.shownName
    }
}

private struct PlanLimitDetent: ViewModifier {
    let fits: Bool
    func body(content: Content) -> some View {
        if fits { content } else { content.presentationDetents([.height(300), .medium]) }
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
        }
    }
}

extension View {
    /// Hosts the plan-limit sheet over everything (the root view, beside `.toastHost()`).
    func planLimitHost() -> some View { modifier(PlanLimitHost()) }
}
