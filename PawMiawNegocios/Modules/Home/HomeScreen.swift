//
//  HomeScreen.swift
//  PawMiawNegocios
//
//  Inicio (web routes/provider.index.tsx): one place's day. Until the
//  business is set up it says so (the setup is on the web); with the plan
//  paused it says that; a role that sees nothing of the day is told so.
//  Otherwise: the clock and setup cards, an invited member's reminders,
//  visits to relocate, families' requests, then the day's board
//  (components/app/today/today-board.tsx) and "Te necesita".
//

import SwiftUI

/// What a role may do on Home (the web's `TodayPermissions`).
struct HomePermissions {
    let checkIn: Bool
    let start: Bool
    let cancel: Bool
    let edit: Bool
    let create: Bool
    let takePayment: Bool
    let price: Bool
    let billView: Bool
    let billSend: Bool
    let reassign: Bool
    let followUps: Bool
    let clients: Bool
    let sign: Bool
    let register: Bool
    /// billing.waive_visit: "Perdonar el cargo" on a no-show the family disputes (docs/family-money.md §5).
    let forgive: Bool

    @MainActor
    init(_ w: Workspace) {
        checkIn = w.can(.appointmentsCheckIn)
        start = w.can(.appointmentsComplete)
        cancel = w.can(.appointmentsCancel)
        edit = w.can(.appointmentsEdit)
        create = w.can(.appointmentsCreate)
        takePayment = w.can(.billingRecordPayment)
        price = w.can(.billingEditInvoice)
        billView = w.canAny(.billingView, .financeDesk, .financeView)
        billSend = w.canAny(.billingEditInvoice, .billingFinalizeInvoice)
        reassign = w.can(.appointmentsAssignAnyone)
        followUps = w.can(.followupsEdit)
        clients = w.can(.clientsView)
        sign = w.can(.recordsApprove)
        register = w.canAny(.salesSell, .billingRecordPayment, .registerManage)
        forgive = w.can(.billingWaiveVisit)
    }
}

/// Everything Home reads, refreshed together (the board every 30 s, as the web).
@MainActor
final class HomeModel: ObservableObject {
    @Published var today: HomeToday?
    @Published var error: String?
    @Published var grooming: HomeGroomingToday?
    @Published var groomingFailed = false
    @Published var homeVisits: HomeVisitsDay?
    @Published var checklist: HomeChecklist?
    /// What a Free business may be offered (its card, HomeOfferCard); read now and then, not every 30 s.
    @Published var offer: PlanOffer?
    private var offerRead: (clinic: String, at: Date)?
    @Published var reminders: [HomeMemberReminder] = []
    @Published var relocations: [HomeRelocationVisit] = []
    @Published var familyRequests: [HomeFamilyRequest] = []
    /// The Home visits day list whole, for "Llegué" and "Terminar" under Domicilio.
    @Published var homeVisitsDay: SvcHomeVisitsDay?
    /// An invited member's welcome, whole (shown over Home while `show`).
    @Published var welcome: HomeWelcomeState?
    /// A business from before the choice of whose history the team sees (owners and admins).
    @Published var asksPatientAccess = false
    /// The grooming settings' "simple stages".
    @Published var simpleStages = false
    @Published private(set) var loading = false

    func load(_ w: Workspace) async {
        guard let current = w.current else { return }
        loading = true
        defer { loading = false }
        let location = w.locationId
        let seesAnything = HomeModel.seesAnything(w)
        let setUp = current.setupCompletedAt != nil
        let asksChecklist = setUp && w.can(.workspaceEdit)
        let asksReminders = setUp && current.role != nil && current.role != "owner"
        let asksRelocations = !w.onlyOwnCare && w.isOwnerOrAdmin && w.can(.appointmentsView) && w.allLocations.contains { $0.status == "paused" }
        let asksAccess = setUp && w.isOwnerOrAdmin
        let asksRequests = setUp && !w.onlyOwnCare && w.canAny(.staysView, .appointmentsView)

        async let todayCall: Result<HomeToday, Error>? = seesAnything && setUp ? await Self.result { () async throws -> HomeToday in try await API.get("/provider-today", query: ["locationId": location]) } : nil
        async let checklistCall: HomeChecklist? = asksChecklist ? try? await API.get("/provider-setup/checklist") : nil
        async let remindersCall: Data? = asksReminders ? try? await API.data("GET", "/provider-member-onboarding", query: [:], body: nil) : nil
        async let relocationsCall: HomeRelocations? = asksRelocations ? try? await API.get("/provider-locations/relocate") : nil
        async let accessCall: TeamPatientAccess? = asksAccess ? try? await API.get(TeamPatientAccess.path) : nil
        async let requestsCall: HomeFamilyRequestList? = asksRequests ? try? await API.get("/provider-requests", query: ["scope": "open", "locationId": location]) : nil

        switch await todayCall {
        case .success(let value)?:
            today = value
            error = nil
        case .failure(let failure)?:
            if !(failure is CancellationError) { error = errorText(failure) }
        case nil:
            today = nil
        }
        checklist = await checklistCall
        let onboardingData = await remindersCall
        let onboarding: HomeMemberOnboarding? = onboardingData.flatMap { try? API.decoder.decode(HomeMemberOnboarding.self, from: $0) }
        reminders = (onboarding?.applicable == true && onboarding?.show != true) ? (onboarding?.reminders ?? []) : []
        welcome = onboarding?.applicable == true ? onboardingData.flatMap { try? API.decoder.decode(HomeWelcomeState.self, from: $0) } : nil
        asksPatientAccess = await accessCall?.needsChoice == true
        relocations = await relocationsCall?.visits ?? []
        familyRequests = await requestsCall?.items ?? []

        // Whoever pays for the plan: the card, and the App Store listening for a purchase approved later.
        if setUp, WorkspaceAccess.managesPlan(current), WorkspaceAccess.isOpen(current) {
            if offerRead?.clinic != current.clinicId || Date().timeIntervalSince(offerRead?.at ?? .distantPast) > 600 || offer?.card != nil && WorkspaceAccess.phase(current) != "free",
               let read = try? await PlanOffer.read() {
                offer = read
                offerRead = (current.clinicId, Date())
                await PlanPurchase.listen(read, organizationId: current.organizationId)
            }
        } else {
            offer = nil
        }

        // Grooming and home visits read their own day lists, as the web's board does.
        let modules = today?.hub?.modules ?? []
        if modules.contains("grooming") {
            do {
                grooming = try await API.get("/provider-grooming/today", query: ["locationId": location])
                groomingFailed = false
            } catch is CancellationError {
            } catch {
                groomingFailed = grooming == nil
            }
        } else {
            grooming = nil
        }
        if modules.contains("home") {
            if let data = try? await API.data("GET", "/provider-home-visits/today", query: ["locationId": location], body: nil) {
                homeVisits = try? API.decoder.decode(HomeVisitsDay.self, from: data)
                homeVisitsDay = try? API.decoder.decode(SvcHomeVisitsDay.self, from: data)
            } else {
                homeVisits = nil
                homeVisitsDay = nil
            }
        } else {
            homeVisits = nil
            homeVisitsDay = nil
        }
        // "Simple stages": asked only where a groom's stage is shown.
        if modules.contains("grooming") || (today?.allVisits ?? []).contains(where: { $0.groomStage != nil }) {
            let settings: SchedGroomSettings? = try? await API.get("/provider-grooming/settings")
            simpleStages = settings?.simpleStages ?? simpleStages
        }
    }

    private static func result<T>(_ work: () async throws -> T) async -> Result<T, Error> {
        do { return .success(try await work()) } catch { return .failure(error) }
    }

    /// Home is the hub: visits, stays, the hospital, money and follow-ups — whichever this role may see.
    static func seesAnything(_ w: Workspace) -> Bool {
        w.canAny(.appointmentsView, .staysView, .hospitalView, .followupsView, .recordsView) || w.moneyLevel >= .charging
    }
}

/// Inicio: the place's day, or what stands before it.
struct HomeScreen: View {
    var body: some View {
        RequireLocation {
            HomeContent()
        }
        .providerPage(L("Home"), root: true)
    }
}

private struct HomeContent: View {
    @EnvironmentObject private var workspace: Workspace
    @StateObject private var model = HomeModel()
    @StateObject private var dayModel = HomeDayModel()
    @State private var actions = HomeActions()
    /// Another day than today (the workspace's): a list to get ready for, or the recap of one gone.
    @State private var otherDay: String?
    /// The one on screen (nil: today), which stays there until the day asked for has been read.
    @State private var shownDay: String?
    @StateObject private var marks = DayMarks()
    /// The week is put away until it is asked for (owner, 30 Nov 2026), each time Home opens.
    @State private var weekOpen = false
    @State private var shownWeek: String?

    /// Booking takes creating visits and seeing clients.
    private var canBook: Bool { workspace.canAll(.appointmentsCreate, .clientsView) }

    private var current: ProviderWorkspace? { workspace.current }

    var body: some View {
        PageScroll(refresh: { await refresh() }) {
            if let current {
                // The plan first, then setup (the gate shows the paused screen; a read-only owner or admin sees the day).
                if workspace.isLocked && !workspace.readOnly {
                    HomeWebNotice(
                        systemImage: "lock",
                        title: WorkspaceAccess.lockedWords(current).title,
                        message: WorkspaceAccess.lockedWords(current).text,
                        actionTitle: L("Open the plan on the web"),
                        path: "/provider/billing",
                        tone: .warning
                    )
                } else if current.setupCompletedAt == nil && !workspace.isLocked {
                    HomeWebNotice(
                        systemImage: "wrench",
                        title: L("Finish setting up your workspace"),
                        message: L("Your business details, hours and services are set up on the web. Home opens here once they are done."),
                        actionTitle: L("Open setup on the web"),
                        path: "/provider",
                        tone: .problem
                    )
                } else if !HomeModel.seesAnything(workspace) {
                    EmptyState(systemImage: "calendar-clock", title: L("Nothing on the Home for your role yet."),
                               message: L("Ask the workspace owner to let your role see visits, stays, the hospital, billing or follow-ups."),
                               accent: Theme.blue, panel: true)
                } else {
                    content
                }
            }
        }
        .reloadsOnScope { await model.load(workspace) }
        .task(id: "\(otherDay ?? "")-\(workspace.scopeVersion)") {
            guard let asked = otherDay else {
                // Today is already here: the other day still fades first.
                if shownDay != nil { try? await Task.sleep(for: .seconds(DayGlideTiming.leaving)) }
                if !Task.isCancelled, otherDay == nil { shownDay = nil }
                return
            }
            await loadDay(asked)
        }
        .task(id: workspace.scopeVersion) {
            // The board is a live screen at the front desk.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { return }
                await model.load(workspace)
            }
        }
        .modifier(HomeActionsHost(actions: actions))
        // From setup's last page: "Set your prices", "Book a visit".
        .onAppear {
            if SetupArrival.take(.prices) { actions.sheet = .setup(.prices) }
            if SetupArrival.take(.visit) { actions.route = .bookVisit(BookingPrefill()) }
        }
        .onChange(of: model.simpleStages) { _, simple in actions.simpleStages = simple }
        // An invited member's welcome opens over Home on their first entry (and stays until they leave it).
        .onChange(of: model.welcome?.show) { _, show in
            if show == true, !actions.showsWelcome, let welcome = model.welcome { actions.openWelcome(welcome) }
        }
    }

    private func refresh() async {
        await model.load(workspace)
        if let otherDay { await loadDay(otherDay) }
    }

    /// Read or not, it becomes the day on screen: what could not be read says so as that day.
    private func loadDay(_ asked: String) async {
        await dayModel.load(asked, workspace, wanted: { otherDay == asked }, then: { shownDay = asked })
    }

    @ViewBuilder
    private var content: some View {
        if let current {
            // What is about to close, before it does: for whoever manages the plan (WorkspaceAccess).
            WorkspacePlanBanners(workspace: current)
            // A workspace set up before onboarding asked confirms its clock and money once.
            if workspace.can(.workspaceEdit) {
                if current.needsRegionConfirmation == true {
                    HomeRegionCard()
                } else {
                    HomeClockCheck()
                }
            }
            if let offer = model.offer, offer.card != nil { HomeOfferCard(offer: offer) { withAnimation { model.offer = nil } } }
            if model.asksPatientAccess { HomePatientAccessCard() }
            // An invited member's items left for later: their signature, their credential, the welcome.
            if !model.reminders.isEmpty {
                HomeRemindersCard(reminders: model.reminders) { id in
                    model.reminders.removeAll { $0.id == id }
                }
            }
            // Visits left at a location the plan paused (owners and admins): move or cancel them.
            if !model.relocations.isEmpty {
                HomeRelocateBanner(visits: model.relocations)
            }
            // Families' requests waiting for an answer.
            HomeRequestsBanner(
                requests: model.familyRequests,
                online: model.today?.needsYou?.onlineRequests
            )
            if let today = model.today {
                let date = today.date ?? ""
                let asked = otherDay ?? date
                let week = workspace.can(.appointmentsView) && !date.isEmpty
                    ? HeaderWeek(day: asked, today: date, marks: marks, open: $weekOpen, shownWeek: $shownWeek, dots: [.visits, .stays], first: WeekDays.shift(date, -366), last: WeekDays.shift(date, 366)) { otherDay = $0 == date ? nil : $0 }
                    : nil
                Group {
                    if let shownDay, !date.isEmpty, shownDay != date {
                        HomeDayView(date: shownDay, asked: asked, today: date, model: dayModel, week: week, retry: { await loadDay(shownDay) },
                                    onToday: { otherDay = nil },
                                    onNewAppointment: canBook ? { actions.newAppointment(day: shownDay) } : nil)
                    } else {
                        HomeBoard(today: today, model: model, week: week, open: { actions.route = $0 })
                    }
                }
                // The week in the header stays still while the day moves around it.
                .glidesBetweenDaysInParts(shown: shownDay ?? date, asked: asked)
                // Opened again, it is the chosen day's week.
                .onChange(of: weekOpen) { _, open in if open { shownWeek = nil } }
            } else if let error = model.error {
                ErrorState(message: error) { await model.load(workspace) }
            } else {
                LoadingState()
            }
            // Under the day's work, which always comes first.
            if workspace.can(.workspaceEdit), let checklist = model.checklist, checklist.complete != true {
                HomeChecklistCard(checklist: checklist) { model.checklist = $0 }
                    .id(workspace.current?.clinicId)
            }
        }
    }
}

/// The week in Home's header, today's and any other day's alike: its button and, once open, the days.
typealias HomeWeek = HeaderWeek

/// "miércoles 4 de noviembre" for the day the server says it is.
enum HomeHeaderDate {
    static func text(_ day: String?) -> String { HomeDayKey.long(day) }
}

/// What only the web does (setup, the plan): the kit's empty state, as a panel, with the way there.
struct HomeWebNotice: View {
    let systemImage: String
    let title: String
    let message: String
    let actionTitle: String
    let path: String
    var tone: NoticeCard.Tone = .info
    @Environment(\.openURL) private var openURL

    var body: some View {
        EmptyState(
            systemImage: systemImage,
            title: title,
            message: message + " " + L("Opens PawMiaw on the web."),
            actionTitle: actionTitle,
            action: { openURL(APIConfig.webOrigin.appendingPathComponent(String(path.dropFirst()))) },
            accent: tone == .problem ? Theme.destructive : tone == .warning ? Theme.mango : Theme.blue,
            panel: true
        )
    }
}

/// "Hoy" follows the place's clock; a place on another zone than this device's is offered this
/// device's — asked, never in one tap (whoever is travelling keeps the place's own), and not
/// offered again once kept.
private struct HomeClockCheck: View {
    @EnvironmentObject private var workspace: Workspace
    @State private var asking = false
    /// The place just changed (its new zone isn't read yet); another place is asked on its own.
    @State private var fixed: String?
    /// "location|zone" pairs kept as they are.
    @AppStorage("home.clock.kept") private var kept = ""

    private var saved: String {
        (workspace.multiLocation ? workspace.selectedLocation?.availability?.timezone ?? workspace.selectedLocation?.timezone : nil)
            ?? workspace.current?.availability?.timezone ?? "UTC"
    }

    private var device: String { TimeZone.current.identifier }

    /// Whose clock it is: the location (the business when it has one).
    private var place: String {
        (workspace.multiLocation ? workspace.selectedLocation?.name : nil)?.nonEmpty ?? workspace.current?.name ?? L("Provider workspace")
    }

    private var keptKey: String { "\((workspace.multiLocation ? workspace.selectedLocation?.id : nil) ?? workspace.current?.clinicId ?? "")|\(saved)|\(device)" }

    private var differs: Bool {
        guard fixed != keptKey, device != saved, !kept.split(separator: "\n").contains(Substring(keptKey)) else { return false }
        let a = TimeZone(identifier: device)?.secondsFromGMT()
        let b = TimeZone(identifier: saved)?.secondsFromGMT()
        return a != b
    }

    private func city(_ zone: String) -> String { PlacesTimeZones.cityName(zone) }

    private func label(_ zone: String) -> String {
        TimeZone(identifier: zone)?.localizedName(for: .generic, locale: .app).map { "\(city(zone)) (\($0))" } ?? city(zone)
    }

    var body: some View {
        if differs {
            NoticeCard(tone: .custom(Theme.mango), title: LF("%@’s clock is set to %@.", place, label(saved)), icon: "clock", look: .banner) {
                Text(LF("This device is on %@. “Today”, opening hours and the day’s totals follow the location’s clock.", label(device)))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
                FlowLayout(spacing: 8) {
                    PMButton(LF("Keep %@", city(saved)), variant: .outline, size: .compact) {
                        kept = (kept.split(separator: "\n").map(String.init).suffix(30) + [keptKey]).joined(separator: "\n")
                    }
                    PMButton(LF("Change to %@", city(device)), variant: .outline, size: .compact) { asking = true }
                }
            }
            .sheet(isPresented: $asking) {
                ConfirmSheet(
                    title: LF("Change %@’s clock to %@?", place, city(device)),
                    message: L("Booked visits keep their moment, so the time they show can change. Opening hours keep their times on the new clock. Change it only if the location is really there."),
                    confirmTitle: L("Change the clock"), accent: .mango, icon: "clock"
                ) { _ in try await fix() }
            }
        }
    }

    private func fix() async throws {
        guard let clinicId = workspace.current?.clinicId else { return }
        let path = "/provider-workspaces/\(clinicId)/availability"
        let query: [String: String?] = ["locationId": workspace.locationId]
        let name = place, key = keptKey
        var availability: [String: JSONValue] = try await API.get(path, query: query)
        availability["timezone"] = .string(device)
        // The web sends the whole availability back with the new zone (the server takes it whole).
        let body = try API.encoder.encode(availability)
        _ = try await API.data("PATCH", path, query: query, body: body)
        Toast.show(LF("%@ now runs on %@.", name, label(device)))
        // After the sheet has closed: hiding the notice takes its sheet with it.
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            fixed = key
            await workspace.refresh()
            announceDataChanged()
        }
    }
}
