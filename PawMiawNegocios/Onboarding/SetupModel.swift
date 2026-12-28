//
//  SetupModel.swift
//  PawMiawNegocios
//
//  Finishing a new business after paying, on the iPhone: the four steps of the
//  web's setup (pawmiaw-web components/app/provider-setup.tsx and setup/*,
//  hooks/use-provider-setup.ts; PawMiawIos docs/onboarding.md). Country and
//  money, the business with its services and prices, the main location with an
//  explicit time zone and its hours, and how you work. Each step saves on Next
//  to the same endpoint the web's does, so setup resumes where it stopped
//  (`GET /provider-setup` answers `nextStep`), on the web or here.
//
//  The drafts live in one model the setup's root owns, so a menu or a picker
//  opened inside a step never resets them.
//

import SwiftUI

// MARK: - What the server says (GET /provider-setup)

nonisolated struct OnboardSetupState: Decodable {
    struct StepStatus: Decodable { let done: Bool?; let missing: [String]? }
    struct Service: Decodable, Hashable {
        let serviceId: String
        let category: String?
        let defaultDurationMinutes: Int?
        let offered: Bool?
        let suggested: Bool?
        let durationMinutes: Int?
        /// Cents in the business currency; nil = no priced catalog item behind it.
        let priceAmount: Int?
        let catalogItemId: String?
    }
    struct Business: Decodable {
        let detailsConfirmed: Bool?
        let name: String?
        let email: String?
        let phone: String?
        let logoUrl: String?
        let enabledCategories: [String]?
        let services: [Service]?
    }
    struct Region: Decodable {
        let confirmed: Bool?
        let country: String?
        let currency: String?
        let currencyLocked: Bool?
        let defaultTaxRateBps: Int?
        let pricesIncludeTax: Bool?
        let clientLanguage: String?
        let cashDifferenceAlertAmount: Int?
    }
    struct Location: Decodable {
        let id: String?
        let name: String?
        let address: String?
        let timezoneConfirmed: Bool?
        let availability: TeamAvailability?
    }
    struct Work: Decodable {
        let usesRooms: Bool?
        let activeRoomCount: Int?
        let maxConcurrentVisits: Int?
        let offersStays: Bool?
    }

    let setupCompletedAt: String?
    let missing: [String]?
    let nextStep: String?
    let steps: [String: StepStatus]?
    let canEdit: Bool?
    let canEditRegion: Bool?
    let business: Business?
    let region: Region?
    let location: Location?
    let work: Work?

    func done(_ step: OnboardStep) -> Bool { steps?[step.rawValue]?.done ?? false }
    func missing(_ step: OnboardStep) -> [String] { steps?[step.rawValue]?.missing ?? [] }
    var offeredServices: [Service] { (business?.services ?? []).filter { $0.offered == true } }
}

/// What a business in each country starts with (public).
struct OnboardCountryDefaults: Decodable {
    struct Entry: Decodable {
        let country: String?
        let currency: String?
        let defaultTaxRateBps: Int?
        let pricesIncludeTax: Bool?
        let language: String?
        let timezone: String?
        /// Cents in `currency`: about five US dollars.
        let cashDifferenceAlertAmount: Int?
    }
    let countries: [Entry]?
}

/// The person setting it up (`GET /users/me`).
struct OnboardPerson: Decodable {
    let name: String?
    let email: String?
    let phone: String?
}

struct OnboardRoom: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let kind: String?
    let capacity: Int?
    let status: String?
}

struct OnboardStayUnit: Decodable, Identifiable, Hashable {
    let id: String
    let name: String?
    let kind: String?
    let capacity: Int?
    let status: String?
}

/// The four steps, in the web's order (lib/provider-setup.ts `SETUP_STEPS`); the plan was step 1.
enum OnboardStep: String, CaseIterable {
    case region, business, location, work

    var number: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 2 }
    static let total = allCases.count + 1
}

// MARK: - The drafts

@MainActor
final class OnboardSetupModel: ObservableObject {
    enum Pane { case details, services }
    struct ServiceDraft: Equatable {
        var offered: Bool
        var minutes: Int
        /// Cents; nil or 0 = no price yet.
        var price: Int?
    }
    enum StayPlace: Equatable { case unanswered, one, many }

    @Published var state: OnboardSetupState?
    @Published var loadError: String?
    @Published var step: OnboardStep = .region
    @Published var pane: Pane = .details
    @Published var saving = false
    @Published var countries: [OnboardCountryDefaults.Entry] = []
    @Published var catalog: TeamServiceCatalog?
    @Published var person: OnboardPerson?

    // Country and money.
    @Published var country = ""
    @Published var currency = "MXN"
    @Published var tax = ""
    @Published var included = true
    @Published var language = "es"
    @Published var cashAlert: Int?
    /// The amount suggested last: while it is still the one in the box, a new currency brings its own.
    private var suggestedAlert: Int?

    // The business.
    @Published var personName = ""
    @Published var personPhone = ""
    @Published var name = ""
    @Published var email = ""
    @Published var phone = ""
    @Published var logo = PhotoDraft()
    @Published var categories: [String] = []
    @Published var services: [String: ServiceDraft] = [:]

    // The main location.
    @Published var address = ""
    @Published var timezone = ""
    @Published var suggestedZone: String?
    @Published var week: [TeamDay] = OnboardSetupModel.preset(.weekdays)
    @Published var editingHours = false
    @Published var buffer = 0

    // How you work.
    @Published var usesRooms = ""
    @Published var capacity = 1
    @Published var rooms: [OnboardRoom] = []
    @Published var units: [OnboardStayUnit] = []
    @Published var stayPlace: StayPlace = .unanswered
    @Published var stayCapacity = 1
    @Published var checkIn = ""
    @Published var checkOut = ""
    @Published var daycareStart = ""
    @Published var daycareEnd = ""
    @Published var allowOnline = false
    @Published var confirmMode = "approve"
    @Published var notice = 0
    @Published var horizon: Int?

    // MARK: Loading

    func load() async {
        loadError = nil
        do {
            async let setupCall: OnboardSetupState = API.get("/provider-setup")
            async let defaultsCall: OnboardCountryDefaults? = try? await API.get("/provider-country-defaults")
            async let catalogCall: TeamServiceCatalog? = try? await API.get("/appointment-services", query: ["scope": "all"])
            async let personCall: OnboardPerson? = try? await API.get("/users/me")
            let loaded = try await setupCall
            countries = (await defaultsCall)?.countries ?? []
            catalog = await catalogCall
            person = await personCall
            state = loaded
            await enter(OnboardStep(rawValue: loaded.nextStep ?? "") ?? .work)
        } catch {
            loadError = errorText(error, fallback: L("We couldn’t load your setup"))
        }
    }

    /// Opens a step with its draft filled from what is saved.
    func enter(_ next: OnboardStep, servicesPane: Bool = false) async {
        guard let state else { return }
        switch next {
        case .region: fillRegion(state)
        case .business: fillBusiness(state, servicesPane: servicesPane)
        case .location: fillLocation(state)
        case .work: await fillWork(state)
        }
        step = next
    }

    // MARK: Country and money (web region-step.tsx `initialRegionDraft`)

    private func fillRegion(_ state: OnboardSetupState) {
        let region = state.region
        currency = region?.currency ?? Workspace.shared.currency
        tax = TeamRegion.percent(region?.defaultTaxRateBps ?? 0)
        included = region?.pricesIncludeTax ?? true
        if region?.confirmed == true {
            country = region?.country?.uppercased() ?? ""
            language = region?.clientLanguage ?? TeamRegion.defaultLanguage(country) ?? "es"
            cashAlert = region?.cashDifferenceAlertAmount
            suggestedAlert = alertDefault(for: currency)
            return
        }
        language = LocalizationManager.shared.currentLanguage.rawValue == "es" ? "es" : "en"
        cashAlert = alertDefault(for: currency)
        suggestedAlert = cashAlert
        // A guess the person confirms: what is saved, else this device's region when we know it.
        let device = Locale.current.region?.identifier.uppercased()
        let guess = region?.country?.uppercased() ?? device.flatMap { code in countries.contains { $0.country == code } ? code : nil }
        country = ""
        if let guess { pick(country: guess) }
    }

    var currencyLocked: Bool { state?.region?.currencyLocked == true }

    /// A country's defaults over the draft; a fixed currency stays.
    func pick(country code: String) {
        country = code
        guard let preset = countries.first(where: { $0.country == code }) else {
            language = TeamRegion.defaultLanguage(code) ?? language
            return
        }
        if !currencyLocked, let value = preset.currency { currency = value }
        tax = TeamRegion.percent(preset.defaultTaxRateBps ?? 0)
        included = preset.pricesIncludeTax ?? included
        language = TeamRegion.defaultLanguage(code) ?? preset.language ?? language
        suggestAlert()
    }

    /// 500 (the owner's choice, 29 Sep 2026), or the currency's own when 500 is next to nothing in it (Colombian pesos).
    private func alertDefault(for currency: String) -> Int {
        max(50_000, countries.first { $0.currency == currency }?.cashDifferenceAlertAmount ?? 0)
    }

    /// The suggestion follows the currency, unless the person typed theirs.
    func suggestAlert() {
        guard cashAlert == suggestedAlert else { return }
        let suggestion = alertDefault(for: currency)
        cashAlert = suggestion
        suggestedAlert = suggestion
    }

    var taxBps: Int? {
        let cleaned = tax.replacingOccurrences(of: "%", with: "").replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Double(cleaned), (0...100).contains(value) else { return nil }
        return Int((value * 100).rounded())
    }

    // MARK: The business (web business-step.tsx)

    private func fillBusiness(_ state: OnboardSetupState, servicesPane: Bool) {
        let business = state.business
        let done = state.done(.business)
        name = (business?.detailsConfirmed == true || done) ? (business?.name ?? "") : ""
        email = business?.email ?? ""
        phone = business?.phone ?? ""
        logo = PhotoDraft()
        categories = business?.enabledCategories ?? []
        var map: [String: ServiceDraft] = [:]
        for service in business?.services ?? [] {
            map[service.serviceId] = ServiceDraft(offered: service.offered ?? false,
                                                  minutes: service.durationMinutes ?? service.defaultDurationMinutes ?? 30,
                                                  price: (service.priceAmount ?? 0) > 0 ? service.priceAmount : nil)
        }
        services = map
        personName = person?.name ?? ""
        personPhone = person?.phone ?? ""
        pane = servicesPane || (business?.detailsConfirmed == true && !done) ? .services : .details
    }

    /// The catalog's services of a category, in its order.
    func catalogServices(_ category: String) -> [TeamServiceCatalog.Service] {
        (catalog?.services ?? []).filter { $0.category == category }
    }

    /// Boarding and daycare may stay on with no service ticked (they can be on for Stays alone).
    static let stayOnly: Set<String> = ["boarding", "daycare"]

    func toggle(category: String) {
        if categories.contains(category) {
            categories.removeAll { $0 == category }
            return
        }
        categories.append(category)
        // A kind of care just chosen offers its usual services, unless some were already ticked.
        // Boarding and daycare too: here the ticks are seen before anything is saved.
        let own = catalogServices(category)
        guard !own.contains(where: { services[$0.id]?.offered ?? false }) else { return }
        let suggested = Dictionary((state?.business?.services ?? []).map { ($0.serviceId, $0.suggested) }, uniquingKeysWith: { a, _ in a })
        // The server's suggestion when it gives one; else every named service, never the catch-alls.
        let knows = own.contains { (suggested[$0.id] ?? nil) != nil }
        var usual = own.filter { knows ? (suggested[$0.id] ?? nil) == true : !($0.id.hasSuffix("_other") || $0.id == "custom_service") }
        if usual.isEmpty { usual = own }
        let usualIds = Set(usual.map(\.id))
        for service in own {
            let draft = services[service.id] ?? ServiceDraft(offered: false, minutes: service.defaultMinutes, price: nil)
            services[service.id] = ServiceDraft(offered: usualIds.contains(service.id), minutes: draft.minutes, price: draft.price)
        }
    }

    func setService(_ service: TeamServiceCatalog.Service, offered: Bool? = nil, minutes: Int? = nil, price: Int?? = nil) {
        var draft = services[service.id] ?? ServiceDraft(offered: false, minutes: service.defaultMinutes, price: nil)
        if let offered { draft.offered = offered }
        if let minutes { draft.minutes = minutes }
        if let price { draft.price = price }
        services[service.id] = draft
    }

    /// The categories that are on, need a service and have none ticked.
    var categoriesWithoutServices: [String] {
        categories.filter { category in
            !Self.stayOnly.contains(category) && !catalogServices(category).contains { services[$0.id]?.offered ?? false }
        }
    }

    /// The ticked services as the server takes them (web `chosen`): a typed price, or 0 to clear a saved one.
    var chosenServices: [[String: Any]] {
        var chosen: [[String: Any]] = []
        let saved = Dictionary((state?.business?.services ?? []).map { ($0.serviceId, $0) }, uniquingKeysWith: { a, _ in a })
        for category in categories {
            for service in catalogServices(category) {
                guard let draft = services[service.id], draft.offered else { continue }
                var row: [String: Any] = ["serviceId": service.id, "durationMinutes": draft.minutes]
                if let price = draft.price, price > 0 {
                    row["priceAmount"] = price
                } else if saved[service.id]?.catalogItemId != nil {
                    row["priceAmount"] = 0
                }
                chosen.append(row)
            }
        }
        return chosen
    }

    // MARK: The main location (web location-step.tsx)

    enum WeekPreset: String, CaseIterable { case weekdays, split, everyDay }

    /// A week to start from: office hours, the split day with Saturday morning, or every day.
    static func preset(_ preset: WeekPreset) -> [TeamDay] {
        let weekday = { (day: String) in TeamHours.weekdays.contains(day) }
        return TeamHours.dayKeys.map { day in
            switch preset {
            case .weekdays:
                return TeamHours.day(day, weekday(day) ? [TeamTimeRange(start: "09:00", end: "17:00")] : [])
            case .split:
                if weekday(day) { return TeamHours.day(day, [TeamTimeRange(start: "09:00", end: "14:00"), TeamTimeRange(start: "16:00", end: "20:00")]) }
                return TeamHours.day(day, day == "saturday" ? [TeamTimeRange(start: "10:00", end: "14:00")] : [])
            case .everyDay:
                return TeamHours.day(day, [TeamTimeRange(start: "09:00", end: "18:00")])
            }
        }
    }

    /// The preset the week is exactly, or nil for one of its own.
    var weekPreset: WeekPreset? { WeekPreset.allCases.first { TeamHours.sameWeek(Self.preset($0), week) } }

    var countryZone: String? { countries.first { $0.country == state?.region?.country?.uppercased() }?.timezone }

    private func fillLocation(_ state: OnboardSetupState) {
        let availability = state.location?.availability
        address = state.location?.address ?? ""
        let confirmed = state.location?.timezoneConfirmed == true
        suggestedZone = Self.preferredZone(countryZone: countryZone, device: TimeZone.current.identifier)
        timezone = confirmed ? (availability?.timezone ?? "") : (suggestedZone ?? "")
        let missingHours = state.missing(.location).contains("hours")
        week = missingHours || !confirmed || (availability?.weeklySchedule ?? []).isEmpty
            ? Self.preset(.weekdays) : TeamHours.ordered(availability?.weeklySchedule ?? [])
        editingHours = false
        buffer = availability?.defaultBufferMinutes ?? 0
    }

    /// The zone a new business starts on: this device's when it keeps the country's time now,
    /// else the country's main zone (web `preferredTimeZone`, without the country's zone list).
    static func preferredZone(countryZone: String?, device: String) -> String? {
        guard let countryZone, let main = TimeZone(identifier: countryZone) else { return device }
        guard let here = TimeZone(identifier: device) else { return countryZone }
        if device == countryZone { return device }
        // Same clock now and the same part of the world: the device's (Cancún, not Mexico City).
        let sameRegion = device.split(separator: "/").first == countryZone.split(separator: "/").first
        return sameRegion && here.secondsFromGMT() == main.secondsFromGMT() ? device : countryZone
    }

    /// The usual visit length, not asked: the length most offered services have (the shorter on a tie).
    var usualVisitLength: Int? {
        var counts: [Int: Int] = [:]
        for service in state?.offeredServices ?? [] {
            let minutes = service.durationMinutes ?? service.defaultDurationMinutes ?? 30
            counts[minutes, default: 0] += 1
        }
        guard let usual = counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }).first?.key else { return nil }
        return TeamHours.durationOptions.min { abs($0 - usual) < abs($1 - usual) }
    }

    var weekHasOpenDay: Bool { week.contains { $0.enabled && !TeamHours.ranges($0).isEmpty } }

    // MARK: How you work (web work-step.tsx, rooms-setup.tsx, stay-setup.tsx)

    /// Areas whose visits happen at the place and can take a room; walks and home visits never do.
    static let placeCategories = ["vet", "emergency", "groomer", "trainer", "other"]

    var placeAreas: [String] {
        let offered = state?.offeredServices ?? []
        return (state?.business?.enabledCategories ?? []).filter { category in
            Self.placeCategories.contains(category) && offered.contains { $0.category == category }
        }
    }

    var offersBoarding: Bool {
        (state?.business?.enabledCategories?.contains("boarding") ?? false) || (state?.offeredServices.contains { $0.category == "boarding" } ?? false)
    }
    var offersDaycare: Bool {
        (state?.business?.enabledCategories?.contains("daycare") ?? false) || (state?.offeredServices.contains { $0.category == "daycare" } ?? false)
    }
    var hasVisits: Bool { state?.offeredServices.contains { $0.category != "boarding" && $0.category != "daycare" } ?? false }

    var activeRooms: [OnboardRoom] { rooms.filter { ($0.status ?? "active") == "active" } }
    var activeUnits: [OnboardStayUnit] { units.filter { ($0.status ?? "active") == "active" && ($0.capacity ?? 0) > 0 } }

    private func fillWork(_ state: OnboardSetupState) async {
        let asks = !placeAreas.isEmpty
        usesRooms = !asks ? "no" : (state.work?.usesRooms).map { $0 ? "yes" : "no" } ?? ""
        capacity = max(1, state.work?.maxConcurrentVisits ?? 1)
        let availability = state.location?.availability
        allowOnline = availability?.allowOnlineBooking ?? false
        confirmMode = availability?.onlineConfirmMode ?? "approve"
        notice = availability?.minBookingNoticeMinutes ?? 0
        horizon = availability?.bookingHorizonDays
        if asks { await loadRooms() }
        if offersBoarding || offersDaycare {
            async let settingsCall: [String: JSONValue]? = try? await API.get("/provider-stays/settings")
            async let unitsCall: [OnboardStayUnit]? = try? await API.get("/provider-stays/units")
            let settings = await settingsCall ?? [:]
            units = await unitsCall ?? []
            checkIn = settings["checkInTime"]?.string ?? ""
            checkOut = settings["checkOutTime"]?.string ?? ""
            daycareStart = settings["daycareStartTime"]?.string ?? ""
            daycareEnd = settings["daycareEndTime"]?.string ?? ""
            let active = activeUnits
            stayPlace = active.count > 1 ? .many : // One place is the only way to start: more are added in Stays.
                .one
            stayCapacity = active.count == 1 ? max(1, active[0].capacity ?? 1) : 1
        }
    }

    func loadRooms() async {
        rooms = (try? await API.get("/provider-rooms")) ?? rooms
    }

    /// The offered services of an area: what its rooms are for.
    func serviceIds(_ category: String) -> [String] {
        (state?.offeredServices ?? []).filter { $0.category == category }.map(\.serviceId)
    }

    /// The first kind of room an area takes (web `roomKindsForCategory`).
    static func roomKind(_ category: String) -> String {
        switch category {
        case "vet", "emergency": "consult"
        case "groomer": "grooming"
        default: "other"
        }
    }

    static func validClock(_ value: String) -> Bool {
        value.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }
}
