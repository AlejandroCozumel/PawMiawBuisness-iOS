//
//  SetupModel.swift
//  PawMiawNegocios
//
//  Finishing a new business after choosing its plan, on the iPhone: the web's setup
//  (pawmiaw-web components/app/provider-setup.tsx and setup/*, hooks/use-provider-setup.ts).
//  Five screens (`OnboardPage`) over the server's four steps: country and money, the business,
//  its services, the main location with its hours, and its spaces. Each one saves on its button
//  to the same endpoint the web's does, so setup resumes where it stopped (`GET /provider-setup`
//  answers `nextStep`), on the web or here. What is typed and not saved is in SetupDraft.swift.
//
//  The answers live in one model the setup's root owns, so a menu or a picker
//  opened inside a step never resets them.
//

import Combine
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
    let serviceIds: [String]?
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
}

// MARK: - The drafts

@MainActor
final class OnboardSetupModel: ObservableObject {
    struct ServiceDraft: Codable, Equatable {
        var offered: Bool
        var minutes: Int
        /// Cents; nil or 0 = no price yet.
        var price: Int?
    }
    enum StayPlace: String, Codable { case one, many }
    /// A room or a stay space being added: its name and how many pets at once.
    struct NewSpace: Codable, Equatable {
        var name = ""
        var capacity = 1
        var typed: String { name.trimmingCharacters(in: .whitespaces) }
    }
    /// The stays' own row in `adding`.
    static let staySpace = "stay"

    @Published var state: OnboardSetupState?
    @Published var loadError: String?
    @Published var page: OnboardPage = .money
    @Published var saving = false
    /// Everything is saved: the last page, before the workspace opens.
    @Published var ready = false
    @Published var countries: [OnboardCountryDefaults.Entry] = []
    @Published var catalog: TeamServiceCatalog?
    @Published var person: OnboardPerson?

    // Country and money.
    @Published var country = ""
    @Published var currency = "MXN"
    @Published var tax = ""
    @Published var included = true
    @Published var language = "es"
    /// The fields under "We'll use".
    @Published var editingMoney = false
    /// Not asked: the Store's settings and Home's checklist have it. Sent as it is.
    var cashAlert: Int?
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
    /// The service whose length and price are open.
    @Published var openService: String?
    /// The kinds of care whose usual services were already offered here.
    var ticked: Set<String> = []

    // The main location.
    @Published var address = ""
    @Published var timezone = ""
    @Published var suggestedZone: String?
    @Published var week: [TeamDay] = OnboardSetupModel.preset(.weekdays)
    @Published var editingHours = false

    // How you work.
    @Published var usesRooms = ""
    @Published var capacity = 1
    @Published var rooms: [OnboardRoom] = []
    @Published var units: [OnboardStayUnit] = []
    @Published var stayPlace: StayPlace = .one
    @Published var stayCapacity = 1
    @Published var checkIn = ""
    @Published var checkOut = ""
    @Published var daycareStart = ""
    @Published var daycareEnd = ""
    @Published var allowOnline = false
    @Published var confirmMode = "approve"
    @Published var adding: [String: NewSpace] = [:]
    /// The rooms, the spaces or the stays' times could not be read: said, never taken for "none".
    @Published var spacesFailed = false

    // What was typed (SetupDraft.swift).
    var key = ""
    var drafts = OnboardDrafts()
    /// Each screen as it was filled from the server.
    var base = OnboardDrafts()
    /// The screens filled since their last save.
    var opened: Set<OnboardPage> = []
    private var keeping: AnyCancellable?

    // MARK: Loading

    func load(user: String?, clinicId: String) async {
        if key.isEmpty, let user {
            key = "\(user).\(clinicId)"
            drafts = OnboardDrafts.read(key)
            keeping = objectWillChange.debounce(for: .milliseconds(400), scheduler: RunLoop.main).sink { [weak self] _ in self?.keepDrafts() }
        }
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
            await enter(startPage(loaded))
        } catch {
            loadError = errorText(error, fallback: L("We couldn’t load your setup"))
        }
    }

    /// The names of the services didn't come with the setup: asked again.
    func loadCatalog() async {
        catalog = (try? await API.get("/appointment-services", query: ["scope": "all"])) ?? catalog
        if page == .services { tickUsual() }
    }

    /// Where setup stopped: the server's next step, and the services once the business is confirmed.
    func startPage(_ state: OnboardSetupState) -> OnboardPage {
        switch OnboardStep(rawValue: state.nextStep ?? "") ?? .work {
        case .region: .money
        case .business: state.business?.detailsConfirmed == true && !(state.business?.enabledCategories ?? []).isEmpty ? .services : .business
        case .location: .location
        case .work: .spaces
        }
    }

    /// Opens a screen: filled from what is saved, with what was typed and not saved over it.
    func enter(_ next: OnboardPage) async {
        guard let state else { return }
        if !opened.contains(next) {
            switch next {
            case .money: fillMoney(state)
            case .business: fillBusiness(state)
            case .services: fillServices(state)
            case .location: fillLocation(state)
            case .spaces: fillSpaces(state)
            }
            let filled = written
            switch next {
            case .money: base.money = filled.money
            case .business: base.business = filled.business
            case .services: base.services = filled.services
            case .location: base.location = filled.location
            case .spaces: base.spaces = filled.spaces
            }
            restore(next)
            opened.insert(next)
        }
        switch next {
        case .services: tickUsual()
        case .location: followCountryZone()
        case .spaces: await loadSpaces()
        default: break
        }
        page = next
    }

    // MARK: Country and money (web region-step.tsx)

    private func fillMoney(_ state: OnboardSetupState) {
        let region = state.region
        currency = region?.currency ?? Workspace.shared.currency
        tax = TeamRegion.percent(region?.defaultTaxRateBps ?? 0)
        included = region?.pricesIncludeTax ?? true
        editingMoney = false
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
            // Nothing to suggest: these three are theirs to say.
            editingMoney = true
            return
        }
        editingMoney = false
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

    private func fillBusiness(_ state: OnboardSetupState) {
        let business = state.business
        name = (business?.detailsConfirmed == true || state.done(.business)) ? (business?.name ?? "") : ""
        email = business?.email ?? ""
        phone = business?.phone ?? ""
        logo = PhotoDraft()
        categories = business?.enabledCategories ?? []
        personName = person?.name ?? ""
        personPhone = person?.phone ?? ""
    }

    private func fillServices(_ state: OnboardSetupState) {
        services = Dictionary((state.business?.services ?? []).map { service in
            (service.serviceId, ServiceDraft(offered: service.offered ?? false,
                                             minutes: service.durationMinutes ?? service.defaultDurationMinutes ?? 30,
                                             price: (service.priceAmount ?? 0) > 0 ? service.priceAmount : nil))
        }, uniquingKeysWith: { first, _ in first })
        openService = nil
        // Saved once: what is ticked is what they chose, nothing more is offered.
        ticked = state.done(.business) ? Set(offeredCategories) : []
    }

    /// The kinds of care the business has on, as saved.
    var offeredCategories: [String] { state?.business?.enabledCategories ?? [] }

    /// The catalog's services of a category, in its order.
    func catalogServices(_ category: String) -> [TeamServiceCatalog.Service] {
        (catalog?.services ?? []).filter { $0.category == category }
    }

    /// Boarding and daycare may stay on with no service ticked (they can be on for Stays alone).
    static let stayOnly: Set<String> = ["boarding", "daycare"]

    func toggle(category: String) {
        if categories.contains(category) { categories.removeAll { $0 == category } } else { categories.append(category) }
    }

    /// A kind of care just chosen starts with its usual services ticked, unless some already are.
    /// Boarding and daycare start with none: their nights and days live in Stays.
    private func tickUsual() {
        guard catalog != nil else { return }
        let untouched = written.services == base.services
        let suggested = Dictionary((state?.business?.services ?? []).map { ($0.serviceId, $0.suggested) }, uniquingKeysWith: { a, _ in a })
        for category in offeredCategories where !ticked.contains(category) && !Self.stayOnly.contains(category) {
            let own = catalogServices(category)
            guard !own.contains(where: { services[$0.id]?.offered ?? false }) else { continue }
            // The server's suggestion when it gives one; else every named service, never the catch-alls.
            let knows = own.contains { (suggested[$0.id] ?? nil) != nil }
            var usual = own.filter { knows ? (suggested[$0.id] ?? nil) == true : !($0.id.hasSuffix("_other") || $0.id == "custom_service") }
            if usual.isEmpty { usual = own }
            for service in usual { setService(service, offered: true) }
        }
        ticked = Set(offeredCategories)
        // Ticked here, not by the person: nothing of theirs to keep yet.
        if untouched { base.services = written.services }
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
        offeredCategories.filter { category in
            !Self.stayOnly.contains(category) && !catalogServices(category).contains { services[$0.id]?.offered ?? false }
        }
    }

    /// The ticked services as the server takes them (web `chosen`): a typed price, or 0 to clear a saved one.
    var chosenServices: [[String: Any]] {
        var chosen: [[String: Any]] = []
        let saved = Dictionary((state?.business?.services ?? []).map { ($0.serviceId, $0) }, uniquingKeysWith: { a, _ in a })
        for category in offeredCategories {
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
        suggestedZone = Self.preferredZone(country: state.region?.country, countryZone: countryZone, device: TimeZone.current.identifier)
        timezone = confirmed ? (availability?.timezone ?? "") : (suggestedZone ?? "")
        let missingHours = state.missing(.location).contains("hours")
        week = missingHours || !confirmed || (availability?.weeklySchedule ?? []).isEmpty
            ? Self.preset(.weekdays) : TeamHours.ordered(availability?.weeklySchedule ?? [])
        editingHours = false
    }

    /// The country changed after this screen was filled: a time zone nobody touched follows it.
    private func followCountryZone() {
        guard state?.location?.timezoneConfirmed != true else { return }
        let untouched = timezone == base.location?.timezone
        suggestedZone = Self.preferredZone(country: state?.region?.country, countryZone: countryZone, device: TimeZone.current.identifier)
        guard untouched, let suggestedZone else { return }
        timezone = suggestedZone
        base.location?.timezone = suggestedZone
    }

    /// The countries with more than one zone (web lib/provider-setup.ts `COUNTRY_ZONES_FALLBACK`), the best known first.
    private static let zones: [String: [String]] = [
        "MX": ["America/Mexico_City", "America/Cancun", "America/Merida", "America/Monterrey", "America/Chihuahua", "America/Ciudad_Juarez", "America/Mazatlan",
               "America/Bahia_Banderas", "America/Hermosillo", "America/Tijuana", "America/Matamoros", "America/Ojinaga"],
        "US": ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu"],
        "CA": ["America/Toronto", "America/Winnipeg", "America/Edmonton", "America/Vancouver", "America/Halifax", "America/St_Johns"],
    ]

    /// The zone a new business starts on (web `preferredTimeZone`): this device's when it is one of the
    /// country's; else the country's zone showing the device's time now (a phone set to Bogotá in
    /// Cancún); else the country's main one.
    static func preferredZone(country: String?, countryZone: String?, device: String) -> String? {
        let zones = [countryZone].compactMap { $0 } + (Self.zones[country?.uppercased() ?? ""] ?? [])
        guard let main = zones.first else { return device }
        if zones.contains(device) { return device }
        guard let here = TimeZone(identifier: device)?.secondsFromGMT() else { return main }
        return zones.first { TimeZone(identifier: $0)?.secondsFromGMT() == here } ?? main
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

    private func fillSpaces(_ state: OnboardSetupState) {
        usesRooms = (state.work?.usesRooms).map { $0 ? "yes" : "no" } ?? ""
        capacity = max(1, state.work?.maxConcurrentVisits ?? 1)
        let availability = state.location?.availability
        allowOnline = availability?.allowOnlineBooking ?? false
        confirmMode = availability?.onlineConfirmMode ?? "approve"
        stayPlace = .one
        stayCapacity = 1
        checkIn = ""
        checkOut = ""
        daycareStart = ""
        daycareEnd = ""
        adding = [:]
    }

    var offersStays: Bool { offersBoarding || offersDaycare }
    /// The stays keep their own list of spaces: chosen here, or there are several already.
    var severalPlaces: Bool { stayPlace == .many || activeUnits.count > 1 }

    /// The stay spaces a pet can spend the night in (backend lib/provider-setup-stays.ts).
    private static let sleepingKinds: Set<String> = ["kennel", "suite", "condo", "run"]

    /// What the list of stay spaces still needs (the server's rule): a night needs a place to sleep, a play area is not one.
    var staysMissing: String? {
        guard offersStays, severalPlaces, adding[Self.staySpace]?.typed.isEmpty != false else { return nil }
        if activeUnits.isEmpty { return L("Add at least one space") }
        if offersBoarding, !activeUnits.contains(where: { Self.sleepingKinds.contains($0.kind ?? "") }) { return L("Add at least one space for the nights") }
        return nil
    }

    /// The rooms and the stays' times and spaces. One that can't be read is said, with "Try again".
    func loadSpaces() async {
        spacesFailed = false
        do {
            if !placeAreas.isEmpty { rooms = try await API.get("/provider-rooms") }
            guard offersStays else { return }
            async let settingsCall: [String: JSONValue] = API.get("/provider-stays/settings")
            async let unitsCall: [OnboardStayUnit] = API.get("/provider-stays/units")
            let settings = try await settingsCall
            units = try await unitsCall
            // Times nobody wrote yet take the saved ones; a draft keeps its own.
            if checkIn.isEmpty { checkIn = settings["checkInTime"]?.string ?? "" }
            if checkOut.isEmpty { checkOut = settings["checkOutTime"]?.string ?? "" }
            if daycareStart.isEmpty { daycareStart = settings["daycareStartTime"]?.string ?? "" }
            if daycareEnd.isEmpty { daycareEnd = settings["daycareEndTime"]?.string ?? "" }
            if drafts.spaces == nil {
                stayPlace = activeUnits.count > 1 ? .many : .one
                stayCapacity = activeUnits.count == 1 ? max(1, activeUnits[0].capacity ?? 1) : 1
            }
            base.spaces = drafts.spaces == nil ? written.spaces : base.spaces
        } catch {
            spacesFailed = true
        }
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

    // MARK: What is still missing, first thing first

    /// Said where the button will be, until the screen can be saved, with the field it is about. Nil once it can.
    var missing: (field: String, text: String)? {
        switch page {
        case .money:
            if state?.canEditRegion == false { return ("country", L("Only the owner or someone who manages billing can set the money. Ask them to finish this step.")) }
            return country.isEmpty ? ("country", L("Choose your country")) : nil
        case .business:
            if name.trimmingCharacters(in: .whitespaces).isEmpty { return ("name", L("Add your business’s name")) }
            if categories.isEmpty { return ("categories", L("Choose what you offer")) }
            if email.trimmingCharacters(in: .whitespaces).isEmpty { return ("email", L("Add your business’s email")) }
            return person != nil && personName.trimmingCharacters(in: .whitespaces).isEmpty ? ("personName", L("Add your name")) : nil
        case .services:
            if catalog == nil { return ("services", L("We couldn’t load the services.")) }
            return categoriesWithoutServices.first.map { ("services-\($0)", LF("Tick at least one service of %@", categoryName($0))) }
        case .location:
            if address.trimmingCharacters(in: .whitespaces).isEmpty { return ("address", L("Add your address or area")) }
            return timezone.isEmpty ? ("timezone", L("Choose the time zone")) : nil
        case .spaces:
            if spacesFailed { return ("rooms", L("We couldn’t read your spaces.")) }
            if !placeAreas.isEmpty {
                if usesRooms.isEmpty { return ("rooms", L("Choose one of the two")) }
                if usesRooms == "yes", activeRooms.isEmpty, !placeAreas.contains(where: { adding[$0]?.typed.isEmpty == false }) { return ("rooms", L("Add at least one space")) }
            }
            return staysMissing.map { ("stays", $0) }
        }
    }

    func categoryName(_ id: String) -> String { catalog?.categories?.first { $0.id == id }?.label ?? id }

    static func validClock(_ value: String) -> Bool {
        value.range(of: #"^([01]\d|2[0-3]):[0-5]\d$"#, options: .regularExpression) != nil
    }
}
