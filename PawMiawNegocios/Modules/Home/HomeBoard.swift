//
//  HomeBoard.swift
//  PawMiawNegocios
//
//  The day's board (web components/app/today/today-board.tsx): families on
//  their way with an emergency first (Home's week is above); the
//  "Hoy" header with the day's activities as tiles (or, for a business that
//  only sees visits, the visits' four numbers as the agenda's filter); the
//  agenda — Todos | Mías and "⋯", the state tabs, a service filter, the
//  sections, each a card in its colour ("Ahora", "Por cobrar", "Próximas",
//  grooms, stays, the hospital, home visits) and "Listo · 3" — and "Te necesita" beside it (below it on a
//  phone). Home is a summary: each part shows a few rows and "Ver todo"
//  opens its page.
//

import SwiftUI

/// Rows each part of the board shows before "Ver todo".
enum HomeCap {
    static let rows = 5
}

struct HomeBoard: View {
    let today: HomeToday
    @ObservedObject var model: HomeModel
    var week: HomeWeek? = nil
    let open: (ProviderRoute) -> Void

    @EnvironmentObject private var workspace: Workspace
    @Environment(HomeActions.self) private var actions: HomeActions?
    @State private var lens: HomeLens = .everyone
    @State private var filter: HomeLane?
    @State private var saved: HomeActivity?
    @State private var service: String?
    @State private var showDone = false
    @State private var width: CGFloat = 0

    private var permissions: HomePermissions { HomePermissions(workspace) }
    private var categories: [String] { workspace.current?.enabledCategories ?? [] }
    private var memberId: String? { today.viewer?.memberId }
    private var activityKey: String? { HomeActivityStore.key(workspace.current?.clinicId, memberId) }
    /// The agenda and "Te necesita" side by side once there is room (web `xl`).
    private var sideBySide: Bool { width >= 940 }

    /// Booking takes creating visits and seeing clients; a walk-in also checking in.
    private var canBook: Bool { permissions.create && permissions.clients }
    private var canWalkIn: Bool { canBook && permissions.checkIn }

    // MARK: Modules and activity

    private var modules: [HomeActivity] {
        let sent = (today.hub?.modules ?? ["appointments"]).compactMap(HomeActivity.init(rawValue:))
        return sent.filter { !($0 == .grooming && model.groomingFailed) }
    }

    private var options: [HomeActivity] { HomeActivity.options(modules) }
    /// With more than one activity the header chooses the activity and the agenda has its own state tabs.
    private var hubHeader: Bool { options.count > 1 }

    private var activity: HomeActivity {
        if let saved, options.contains(saved) { return saved }
        if let stored = HomeActivityStore.read(activityKey), options.contains(stored) { return stored }
        return options.first ?? .all
    }

    private var showsVisits: Bool { modules.contains(.appointments) && activity.shows(.appointments) }
    private var entries: [HomeHubEntry] { today.hub?.entries ?? [] }
    private var allVisits: [HomeVisit] { today.allVisits }

    /// Under Todos, a patient whose visit is still on the agenda shows once — as the visit.
    private func hubEntries(for activity: HomeActivity, hiding onAgenda: Set<String>) -> [HomeHubEntry] {
        return entries.filter { entry in
            guard let module = HomeActivity(rawValue: entry.module ?? ""), activity.shows(module) else { return false }
            if activity == .all, let source = entry.sourceAppointmentId, onAgenda.contains(source) { return false }
            return true
        }
    }

    private var hospitalized: Set<String> {
        Set(entries.filter { $0.module == "hospital" }.compactMap(\.sourceAppointmentId))
    }

    private var allGroomItems: [HomeGroomItem] {
        (model.grooming?.items ?? []).filter { SvcGroomStage.all.contains($0.groomStage ?? "") }
    }

    private func count(_ option: HomeActivity) -> Int {
        let seen = allVisits.filter { $0.laneValue != .missed }
        let visitIds = Set(allVisits.map(\.id))
        let extraGrooms = allGroomItems.filter { $0.groomStage != "done" && !visitIds.contains($0.appointmentId) }
        switch option {
        case .all:
            let onAgenda = Set(seen.filter { [.upcoming, .waiting, .inService].contains($0.laneValue) }.map(\.id))
            return seen.count + extraGrooms.count + hubEntries(for: .all, hiding: onAgenda).count
        case .appointments: return seen.count
        case .grooming:
            if model.grooming != nil { return allGroomItems.filter { $0.groomStage != "done" }.count }
            return seen.filter { $0.serviceCategory == "groomer" }.count
        case .home: return model.homeVisits?.counts?.total ?? entries.filter { $0.module == "home" }.count
        default: return entries.filter { $0.module == option.rawValue }.count
        }
    }

    /// The tile's second line: the one thing about that activity worth knowing at a glance.
    private func hint(_ option: HomeActivity) -> String? {
        let counts = today.counts
        switch option {
        case .appointments:
            if let late = counts?.late, late > 0 { return LF("%d running late", late) }
            if let missed = counts?.missed, missed > 0 { return LF("%d missed@home", missed) }
            return nil
        case .grooming:
            let needing = groomsNeeding.count
            if needing > 0 { return LF("%d need you", needing) }
            let ready = (model.grooming?.items ?? []).filter { $0.groomStage == "ready" }.count
            return ready > 0 ? LF("%d ready for pickup", ready) : nil
        case .stays:
            let of = entries.filter { $0.module == "stays" }
            let late = of.filter { $0.late == true }.count
            let leaving = of.filter { $0.status == "leaving" }.count
            if late > 0 { return LF("%d late@stays", late) }
            return leaving > 0 ? LF("%d leaving today", leaving) : nil
        case .hospital:
            let due = entries.filter { $0.module == "hospital" }.reduce(0) { $0 + ($1.attention ?? 0) }
            if due == 0 { return nil }
            return due == 1 ? L("1 treatment needs someone") : LF("%d treatments need someone", due)
        case .home:
            let late = model.homeVisits?.counts?.late ?? entries.filter { $0.module == "home" && $0.late == true }.count
            return late > 0 ? LF("%d late@stays", late) : nil
        case .all:
            return nil
        }
    }

    private func attention(_ option: HomeActivity) -> Bool {
        switch option {
        case .appointments: return (today.counts?.late ?? 0) > 0
        case .grooming: return !groomsNeeding.isEmpty
        case .all: return false
        case .home:
            if let late = model.homeVisits?.counts?.late { return late > 0 }
            return entries.contains { $0.module == "home" && $0.late == true }
        default: return entries.contains { $0.module == option.rawValue && $0.late == true }
        }
    }

    /// Only a tile the person picks is remembered; a switch made for them (a visit filter) lasts until they leave.
    private func pick(_ option: HomeActivity, remember: Bool = true) {
        saved = option
        if remember { HomeActivityStore.save(activityKey, option) }
        if option != .appointments { service = nil }
    }

    private func pickFilter(_ next: HomeLane?) {
        filter = next
        if !showsVisits { pick(.appointments, remember: false) }
    }

    // MARK: Visits

    private var showsLens: Bool { today.viewer?.seesAllVisits == true && permissions.start && memberId != nil }
    private var onlyMine: Bool { showsLens && lens == .mine }

    private var serviceOptions: [String] {
        var seen: [String] = []
        for visit in allVisits { if let category = visit.serviceCategory, !seen.contains(category) { seen.append(category) } }
        return seen
    }

    private var activeService: String? {
        guard activity == .appointments, let service, serviceOptions.contains(service) else { return nil }
        return service
    }

    private func matchesLens(_ assignedId: String?) -> Bool {
        !onlyMine || assignedId == memberId
    }

    private func visible(_ visit: HomeVisit) -> Bool {
        matchesLens(visit.assigned?.id) && (activeService == nil || visit.serviceCategory == activeService)
    }

    private func lane(_ key: HomeLane) -> [HomeVisit] { today.lane(key).filter(visible) }

    private func groomLane(_ item: HomeGroomItem) -> HomeLane? {
        if let visit = allVisits.first(where: { $0.id == item.appointmentId }) {
            return visit.laneValue
        }
        switch item.groomStage {
        case "waiting": return .waiting
        case "bath", "styling": return .inService
        case "ready":
            // Ready to pick up still means in our care. Only the billing state puts a groom at the desk.
            return ["needs_price", "unpaid"].contains(item.billing ?? "") ? .toPay : .inService
        case "scheduled": return .upcoming
        case "done": return .done
        default: return nil
        }
    }

    private func hubLane(_ entry: HomeHubEntry) -> HomeLane? {
        switch entry.module {
        case "hospital":
            switch entry.status {
            case "pending": return .waiting
            case "admitted": return .inService
            default: return nil
            }
        case "stays":
            switch entry.status {
            case "checked_in", "leaving": return .inService
            case "checked_out": return .done
            case "confirmed", "requested": return .upcoming
            default: return nil
            }
        case "home":
            switch entry.status {
            case "in_progress", "checked_in", "leaving": return .inService
            case "done", "checked_out": return .done
            case "missed": return .missed
            default: return .upcoming
            }
        default:
            return nil
        }
    }

    private struct ScheduleRows {
        let visits: [VisitGroup]
        let grooms: [HomeGroomItem]
        let hub: [HomeHubEntry]

        var count: Int {
            visits.reduce(grooms.count + hub.count) { total, group in
                total + group.visits.count + group.sessions.count
            }
        }
    }

    /// Use the same rows for the badges, the cards and the empty state.
    private func scheduleRows(for target: HomeLane?) -> ScheduleRows {
        let visits = showsVisits ? groups(for: target) : []
        let agenda = activity == .all && showsVisits ? allVisits.filter(visible) : []
        let groomIds = Set(agenda.map(\.id))
        let hospitalSourceIds = Set(agenda.filter { [.upcoming, .waiting, .inService].contains($0.laneValue) }.map(\.id))
        let grooms = modules.contains(.grooming) && activity.shows(.grooming) ? allGroomItems.filter { item in
            !groomIds.contains(item.appointmentId) && matchesLens(item.groomer?.id) && (target == nil || groomLane(item) == target)
        } : []
        let hub = hubEntries(for: activity, hiding: hospitalSourceIds).filter { entry in
            guard let module = HomeActivity(rawValue: entry.module ?? ""), modules.contains(module) else { return false }
            return matchesLens(entry.assignedId) && (target == nil || hubLane(entry) == target)
        }
        return ScheduleRows(visits: visits, grooms: grooms, hub: hub)
    }

    private func filterTabCount(_ target: HomeLane?) -> Int {
        let finishedVisits = showsVisits && target == nil ? HomeFold.together(lane(.done)).count : 0
        return scheduleRows(for: target).count + finishedVisits
    }

    private var groomsNeeding: [HomeGroomItem] { (model.grooming?.items ?? []).filter { $0.attention != nil } }
    private var lateHomeVisits: [HomeHomeVisit] { (model.homeVisits?.items ?? []).filter { $0.late == true } }

    private var earlierOpen: Bool { (today.needsYou?.unfinished?.count ?? 0) > 0 }
    /// No visit left on today's board while some from other days are still open.
    private func onlyEarlierWork(_ rows: ScheduleRows) -> Bool {
        filter == nil && !onlyMine && earlierOpen && showsVisits && rows.count == 0
    }

    private var longestWait: Int? { lane(.waiting).compactMap(\.waitingMinutes).max() }

    // MARK: Body

    var body: some View {
        let needs = HomeNeedsYou(today: today, model: model, permissions: permissions, grooms: groomsNeeding, lateHome: lateHomeVisits, open: open)
        let rows = scheduleRows(for: filter)
        VStack(alignment: .leading, spacing: 16) {
            let arrivals = (today.arrivals ?? []).filter(\.isOpen)
            if !arrivals.isEmpty {
                HomeArrivalsBlock(arrivals: arrivals, canAct: permissions.checkIn)
                    .movesWithDay()
            }
            header
            // One board in both: folding the sidebar can change the layout, never what is open in it.
            let layout = sideBySide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 16))
            // Urgent red items (missed hospital doses, overdue checkouts, late home visits) or earlier-day open work lead on iPhone.
            let needsFirst = !sideBySide && (needs.hasUrgent || onlyEarlierWork(rows))
            layout {
                if needs.hasAnything && needsFirst { needs }
                board(rows).frame(maxWidth: .infinity, alignment: .top)
                if needs.hasAnything && !needsFirst { needs.frame(width: sideBySide ? 352 : nil) }
            }
            .movesWithDay()
            // "All clear" only when it is: never under a late visit or a groom that needs someone.
            if !needs.hasAnything {
                HStack(spacing: 6) {
                    Glyph("badge-check", size: 16).foregroundStyle(Theme.blue)
                    Text(L("Nothing else needs you today.")).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                }
                .padding(.horizontal, 4)
                .movesWithDay()
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .opacity(model.loading && model.today == nil ? 0.7 : 1)
    }

    // MARK: The "Hoy" header

    @ViewBuilder
    private var header: some View {
        if canBook {
            ModuleHeader(icon: "calendar-clock", title: L("Today"), subtitle: HomeDayKey.long(today.date), accent: Theme.blue, tool: week?.button, drawer: week?.strip, stats: stats, storageKey: "home") {
                if canWalkIn, let actions {
                    PMButton(L("Walk-in"), systemImage: "zap", variant: .outline) { actions.walkIn() }
                }
                if canBook, let actions {
                    PMButton(L("New appointment"), systemImage: "calendar-plus") { actions.newAppointment() }
                }
            }
        } else {
            ModuleHeader(icon: "calendar-clock", title: L("Today"), subtitle: HomeDayKey.long(today.date), accent: Theme.blue, tool: week?.button, drawer: week?.strip, stats: stats, storageKey: "home")
        }
    }

    private var stats: [ModuleStat] {
        if hubHeader {
            // What the day holds, by activity. The visit states live in the agenda.
            return options.map { option in
                ModuleStat(option.rawValue, label: option.label, value: "\(count(option))", hint: hint(option), icon: option.icon,
                           accent: option.accent, attention: attention(option), active: activity == option,
                           action: { pick(option); filter = nil })
            }
        }
        guard modules.contains(.appointments) else { return [] }
        // Only visits here: the header's numbers are the agenda's filter.
        let counts = today.counts
        let late = counts?.late ?? 0, missed = counts?.missed ?? 0
        return [
            ModuleStat("visits", label: L("Visits today"), value: "\(filterTabCount(nil))",
                       hint: late > 0 ? LF("%d running late", late) : (missed > 0 ? LF("%d missed@home", missed) : nil),
                       icon: "calendar-clock", accent: Theme.aqua, attention: late > 0, active: filter == nil, action: { pickFilter(nil) }),
            ModuleStat("waiting", label: L("Waiting@home"), value: "\(filterTabCount(.waiting))", hint: longestWait.map { LF("Longest %d min", $0) },
                       icon: "clock-3", accent: Theme.mango, attention: (longestWait ?? 0) >= 20, active: filter == .waiting,
                       action: { pickFilter(filter == .waiting ? nil : .waiting) }),
            ModuleStat("in", label: HomeText.inServiceTitle(categories), value: "\(filterTabCount(.inService))", icon: "stethoscope", accent: Theme.blue,
                       active: filter == .inService, action: { pickFilter(filter == .inService ? nil : .inService) }),
            ModuleStat("pay", label: L("Unpaid visits"), value: "\(filterTabCount(.toPay))",
                       hint: today.collectedToday.map { LF("%@ collected today", Money.format($0, currency: today.currency)) },
                       icon: "hand-coins", accent: Theme.pink, active: filter == .toPay,
                       action: { pickFilter(filter == .toPay ? nil : .toPay) }),
        ]
    }

    // MARK: The Agenda card

    private var boardTitle: String {
        if !hubHeader, let filter {
            return filter == .inService ? HomeText.inServiceTitle(categories) : (filter == .waiting ? L("Waiting@home") : L("Unpaid visits"))
        }
        return activity == .all || activity == .appointments ? L("Schedule@home") : activity.label
    }

    @ViewBuilder
    private var boardTrailing: some View {
        HStack(spacing: 6) {
            if filter != nil && !hubHeader {
                Button { filter = nil } label: { Chip(text: L("See everything"), tone: .muted, icon: "x") }
                    .buttonStyle(.plain)
            }
            if showsLens && (showsVisits || [.grooming, .stays, .hospital, .home].contains(activity)) {
                Segmented(options: [.init(HomeLens.everyone, L("Everyone@home")), .init(HomeLens.mine, L("Mine"))], selection: $lens, look: .raised, label: L("Whose"))
            }
            if permissions.reassign && showsVisits, let actions, let date = today.date {
                Menu {
                    Button { actions.reassignDay(date) } label: { GlyphLabel(L("Someone is off? Move their day"), icon: "users") }
                } label: {
                    IconCircleLabel(size: 32, bordered: false)
                }
                .accessibilityLabel(L("More options"))
            }
        }
    }

    private var boardHeading: some View {
        Text(boardTitle).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
            .accessibilityAddTraits(.isHeader)
    }

    private func board(_ rows: ScheduleRows) -> some View {
        // Each part of the day is a card in its own colour, under the agenda's title and tabs.
        VStack(alignment: .leading, spacing: 12) {
            // With large text the controls go under the title, which never breaks inside a word.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    boardHeading.fixedSize()
                    Spacer(minLength: 8)
                    boardTrailing
                }
                VStack(alignment: .leading, spacing: 8) {
                    boardHeading
                    boardTrailing
                }
            }
            .padding(.horizontal, 4)
            if hubHeader && showsVisits {
                // Where each visit or in-house pet stands: the agenda's own tabs, under its title.
                StatusTabs(options: [
                    (value: HomeLaneFilter.all, title: L("Everything"), count: filterTabCount(nil)),
                    (value: HomeLaneFilter.waiting, title: L("Waiting@home"), count: filterTabCount(.waiting)),
                    (value: HomeLaneFilter.inService, title: HomeText.inServiceTitle(categories), count: filterTabCount(.inService)),
                    (value: HomeLaneFilter.toPay, title: L("Unpaid visits"), count: filterTabCount(.toPay)),
                ], selection: Binding(get: { HomeLaneFilter(filter) }, set: { filter = $0.lane }),
                           tones: [.waiting: .waiting, .inService: .active, .toPay: .toPay])
                .modifier(BleedingTabs(bleeds: !sideBySide))
            }
            if activity == .appointments && serviceOptions.count > 1 {
                StatusTabs(options: [(value: String?.none, title: L("Every service"), count: Int?.none)]
                           + serviceOptions.map { (value: Optional($0), title: HomeServiceName.label($0), count: Int?.none) },
                           selection: Binding(get: { activeService }, set: { service = $0 }),
                           tones: Dictionary(serviceOptions.map { (Optional($0), ChipTone.hue(Hue.category($0))) }, uniquingKeysWith: { first, _ in first }))
                .modifier(BleedingTabs(bleeds: !sideBySide))
            }
            if showsVisits { visitGroups(rows) }
            let showsModuleEmptyState = filter == nil && !onlyMine && activity != .all && activity != .appointments
            if modules.contains(.grooming) && activity.shows(.grooming) {
                HomeGroomingSection(data: model.grooming, itemsOverride: rows.grooms, full: activity == .grooming && showsModuleEmptyState)
            }
            ForEach([HomeActivity.stays, .hospital, .home], id: \.self) { module in
                if modules.contains(module) && activity.shows(module) {
                    // Under its own tile Domicilio is the Home visits day list, with "Llegué" and "Terminar".
                    if module == .home && activity == .home && showsModuleEmptyState && model.homeVisitsDay != nil {
                        HomeHomeVisitsSection(day: model.homeVisitsDay)
                    } else {
                        HomeHubSection(module: module, entries: rows.hub.filter { $0.module == module.rawValue },
                                       memberId: memberId, showEmpty: activity == module && showsModuleEmptyState)
                    }
                }
            }
            if rows.count == 0 && !showsVisits && !showsModuleEmptyState {
                VStack(spacing: 0) {
                    EmptyState(
                        systemImage: "badge-check",
                        title: onlyMine ? L("Nothing assigned to you right now.") : L("Nothing here right now."),
                        accent: Theme.blue
                    )
                    if onlyMine {
                        PMButton(L("See everyone"), variant: .outline, size: .header) { lens = .everyone }
                            .padding(.top, -12)
                            .padding(.bottom, 24)
                    }
                }
                .frame(maxWidth: .infinity)
                .listCard()
            }
            if filter == nil && showsVisits {
                doneSection
            }
        }
    }

    /// The tabs have the page's gutter inside them: on a phone they slide under both edges.
    private struct BleedingTabs: ViewModifier {
        let bleeds: Bool
        func body(content: Content) -> some View { content.padding(.horizontal, bleeds ? -16 : -12) }
    }

    private struct VisitGroup: Identifiable {
        let id: String
        let title: String
        let color: Color
        let visits: [HomeFoldedVisit]
        let sessions: [HomeSession]
    }

    /// The agenda in the order the day needs it: who is here now, who pays, who comes next.
    private func groups(for filter: HomeLane?) -> [VisitGroup] {
        let inSession: (HomeVisit) -> Bool = { visit in
            visit.group?.kind == "session" && [.upcoming, .waiting, .inService].contains(visit.laneValue)
        }
        let sessions = (today.sessions ?? []).filter { $0.status == "active" && matchesLens($0.assignedMember?.id) }
        func sessionKey(_ session: HomeSession) -> (group: String, lane: HomeLane)? {
            let staying = session.staying
            let lane = sessionLane(session)
            let ahead = staying.contains { $0.status == "scheduled" } || staying.isEmpty
            if let filter, filter != lane { return nil }
            return lane != .upcoming ? ("now", lane) : (ahead ? ("upcoming", lane) : nil)
        }
        let definitions: [(String, String, Color, [HomeLane])] = [
            ("now", L("Now@home"), Theme.blue, [.inService, .waiting]),
            ("to_pay", L("Unpaid visits"), Theme.pink, [.toPay]),
            ("upcoming", L("Upcoming@home"), Theme.aqua, [.upcoming]),
        ]
        return definitions.compactMap { key, title, color, lanes in
            if let filter, !lanes.contains(filter) { return nil }
            let visits = lanes.flatMap { lane($0) }.filter { (filter == nil || $0.laneValue == filter) && !inSession($0) }
            let folded = HomeFold.together(HomeFold.sorted(visits))
            let groupSessions = sessions.filter { sessionKey($0)?.group == key }
            guard !folded.isEmpty || !groupSessions.isEmpty else { return nil }
            return VisitGroup(id: key, title: title, color: color, visits: folded, sessions: groupSessions)
        }
    }

    private enum GroupRow: Identifiable {
        case session(HomeSession)
        case visit(HomeFoldedVisit)
        var id: String {
            switch self {
            case .session(let session): "session-\(session.id)"
            case .visit(let folded): folded.id
            }
        }
    }

    @ViewBuilder
    private func visitGroups(_ rows: ScheduleRows) -> some View {
        let groups = rows.visits
        if groups.isEmpty {
            // Only suppress the empty card when other sections below are actually displaying rows.
            if rows.count == 0 {
                let hasDoneBelow = filter == nil && (lane(.done).count + lane(.missed).count > 0)
                let nothingToday = filter == nil && !onlyMine && !hasDoneBelow
                VStack(spacing: 0) {
                    if let activeFilter = filter {
                        EmptyState(
                            systemImage: activeFilter == .waiting ? "clock-3" : (activeFilter == .toPay ? "hand-coins" : "badge-check"),
                            title: HomeBoard.emptyText(activeFilter),
                            message: onlyMine ? L("Nothing assigned to you is in this stage right now.") : L("Nothing is in this stage right now."),
                            accent: Theme.blue
                        )
                        FlowLayout(spacing: 8, centered: true) {
                            PMButton(L("See everything"), variant: .outline, size: .header) { filter = nil }
                            if onlyMine {
                                PMButton(L("See everyone"), variant: .outline, size: .header) { lens = .everyone }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, -12)
                        .padding(.bottom, 24)
                    } else if onlyMine {
                        EmptyState(
                            systemImage: "user-round",
                            title: L("Nothing assigned to you right now."),
                            message: hasDoneBelow ? L("Finished visits are below.") : L("Switch to Everyone to see all of today’s schedule."),
                            accent: Theme.blue
                        )
                        PMButton(L("See everyone"), variant: .outline, size: .header) { lens = .everyone }
                            .padding(.top, -12)
                            .padding(.bottom, 24)
                    } else {
                        EmptyState(
                            systemImage: nothingToday ? "calendar-clock" : "badge-check",
                            title: nothingToday ? L("Nothing booked for today") : (earlierOpen ? L("Nothing left today") : L("Everyone has been seen")),
                            message: nothingToday ? L("Walk-ins and new bookings show up here as they come.") : (earlierOpen ? L("Some visits from other days are still open.") : L("Finished visits are below.")),
                            accent: Theme.blue
                        )
                        if nothingToday {
                            FlowLayout(spacing: 8, centered: true) {
                                if canWalkIn, let actions {
                                    PMButton(L("Walk-in"), systemImage: "zap", variant: .outline, size: .header) { actions.walkIn() }
                                }
                                if canBook, let actions {
                                    PMButton(L("New appointment"), systemImage: "calendar-plus", size: .header) { actions.newAppointment() }
                                }
                                RouteLink(ProviderRoute.section(.schedule)) {
                                    PMButtonContent(title: L("Open the schedule"), icon: "calendar-days", variant: .link, size: .slim)
                                }
                                .buttonStyle(.pm(.link, size: .slim))
                            }
                            .padding(.horizontal, 16)
                            .padding(.top, -12)
                            .padding(.bottom, 24)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .listCard()
            }
        } else {
            ForEach(groups) { group in
                let rows = group.sessions.map(GroupRow.session) + group.visits.map(GroupRow.visit)
                HomeStrip(storageKey: "board:\(group.id)", title: group.title, count: rows.count, dot: group.color) {
                    RowList(items: Array(rows.prefix(HomeCap.rows))) { row in
                        switch row {
                        case .session(let session):
                            HomeSessionRow(session: session, stateLabel: HomeText.laneLabel(sessionLane(session), categories: categories))
                        case .visit(let folded):
                            HomeVisitRow(
                                visit: folded.visit,
                                together: folded.together,
                                stateLabel: stateLabel(folded.visit),
                                hospitalized: hospitalized.contains(folded.visit.id),
                                compact: false,
                                permissions: permissions,
                                categories: categories,
                                open: open
                            )
                        }
                    }
                    if rows.count > HomeCap.rows {
                        HomeStripMore(more: rows.count - HomeCap.rows, route: .section(.schedule))
                    }
                }
            }
        }
    }

    private func sessionLane(_ session: HomeSession) -> HomeLane {
        let staying = session.staying
        if staying.contains(where: { $0.status == "in_progress" }) { return .inService }
        if staying.contains(where: { $0.status == "checked_in" }) { return .waiting }
        return .upcoming
    }

    /// The row's one-word state (a groom under way says its stage itself, in the row).
    private func stateLabel(_ visit: HomeVisit) -> String {
        HomeText.laneLabel(visit.laneValue, categories: categories)
    }

    static func emptyText(_ lane: HomeLane?) -> String {
        switch lane {
        case .upcoming: L("Nobody else is booked today.")
        case .waiting: L("Nobody is waiting.")
        case .inService: L("Nobody is in right now.")
        case .toPay: L("Nothing waiting at the desk.")
        default: L("Nothing here right now.")
        }
    }

    /// "Listo · 3 · Sin realizar: 1": the day's finished and missed visits, folded.
    @ViewBuilder
    private var doneSection: some View {
        let done = lane(.done)
        let missed = lane(.missed)
        if done.count + missed.count > 0 {
            VStack(alignment: .leading, spacing: 0) {
                Button {
                    withAnimation(.easeOut(duration: 0.2)) { showDone.toggle() }
                } label: {
                    HStack(spacing: 12) {
                        (Text(L("Done@home") + " · \(done.count)").font(Theme.text(14, weight: .heavy)).foregroundColor(Theme.inkStrong)
                         + Text(missed.isEmpty ? "" : " · " + LF("%d missed@home", missed.count)).font(Theme.text(14, weight: .bold)).foregroundColor(Theme.inkSoft))
                        Spacer(minLength: 0)
                        Glyph("chevron-down", size: 16)
                            .foregroundStyle(Theme.inkSoft)
                            .rotationEffect(.degrees(showDone ? 180 : 0))
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(showDone ? .isSelected : [])
                if showDone {
                    let rows = HomeFold.together(HomeFold.sorted(done + missed))
                    RowDivider()
                    RowList(items: Array(rows.prefix(HomeCap.rows * 2))) { folded in
                        HomeVisitRow(visit: folded.visit, together: folded.together, stateLabel: stateLabel(folded.visit), hospitalized: false, compact: true, permissions: permissions, categories: categories, open: open)
                    }
                    if rows.count > HomeCap.rows * 2 {
                        HomeStripMore(more: rows.count - HomeCap.rows * 2, route: .section(.appointments))
                    }
                }
            }
            .listCard()
        }
    }
}

enum HomeLens: Hashable { case everyone, mine }

/// The agenda's state tabs: everything, or one lane.
enum HomeLaneFilter: Hashable {
    case all, waiting, inService, toPay

    init(_ lane: HomeLane?) {
        switch lane {
        case .waiting: self = .waiting
        case .inService: self = .inService
        case .toPay: self = .toPay
        default: self = .all
        }
    }

    var lane: HomeLane? {
        switch self {
        case .all: nil
        case .waiting: .waiting
        case .inService: .inService
        case .toPay: .toPay
        }
    }
}

/// A visit and the family's other pets booked with it in the same step of the day: one row.
struct HomeFoldedVisit: Identifiable {
    let visit: HomeVisit
    var together: [HomeVisit]
    var id: String { visit.id }
}

enum HomeFold {
    private static func triageRank(_ priority: String?) -> Int {
        switch priority {
        case "critical": 0
        case "urgent": 1
        case "stable": 2
        default: 3
        }
    }

    /// In a group: the visit under way first, then the longest wait (by triage), then by time.
    static func sorted(_ visits: [HomeVisit]) -> [HomeVisit] {
        visits.sorted { left, right in
            if left.laneValue.order != right.laneValue.order { return left.laneValue.order < right.laneValue.order }
            if left.laneValue == .waiting {
                let a = triageRank(left.triagePriority), b = triageRank(right.triagePriority)
                if a != b { return a < b }
                return (left.waitingMinutes ?? 0) > (right.waitingMinutes ?? 0)
            }
            return (left.startsAt ?? "") < (right.startsAt ?? "")
        }
    }

    static func together(_ visits: [HomeVisit]) -> [HomeFoldedVisit] {
        var out: [HomeFoldedVisit] = []
        var index: [String: Int] = [:]
        for visit in visits {
            guard let group = visit.group, group.kind == "household", visit.laneValue != .missed else {
                out.append(HomeFoldedVisit(visit: visit, together: []))
                continue
            }
            let key = "\(group.id):\(visit.laneValue.rawValue)"
            if let lead = index[key] {
                out[lead].together.append(visit)
            } else {
                index[key] = out.count
                out.append(HomeFoldedVisit(visit: visit, together: []))
            }
        }
        return out
    }
}

/// A service category's name (lib/service-provider-display.ts).
enum HomeServiceName {
    static func label(_ category: String) -> String {
        switch category {
        case "vet": L("Veterinary clinic")
        case "emergency": L("Emergency")
        case "groomer": L("Grooming")
        case "boarding": L("Boarding")
        case "daycare": L("Daycare")
        case "sitter": L("Pet sitting")
        case "walker": L("Dog walking")
        case "trainer": L("Training")
        default: L("Other")
        }
    }
}
