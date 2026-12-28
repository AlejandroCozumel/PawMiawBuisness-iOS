//
//  Workspace.swift
//  PawMiawNegocios
//
//  The business this person is working in, the place ("sede") this device
//  works at, and what the person may do there. One object for the whole app:
//  screens read `@EnvironmentObject var workspace: Workspace`, and code that
//  isn't a view reads `Workspace.shared`.
//
//  Locations follow the web (hooks/use-provider-locations.ts): each business
//  remembers the place chosen on this device; with one active place nothing
//  is sent (`locationId == nil`); owners and admins with two or more may
//  choose "Todas las sedes", and then pages that belong to one place ask
//  which one first (`RequireLocation`).
//

import Foundation
import SwiftUI

struct WorkspaceAvailability: Codable, Hashable {
    let timezone: String?
}

struct ProviderWorkspace: Codable, Identifiable, Hashable {
    let clinicId: String
    let organizationId: String
    let name: String
    let slug: String?
    let email: String?
    let phone: String?
    let address: String?
    let availability: WorkspaceAvailability?
    let enabledCategories: [String]
    let status: String?
    let role: String?
    let plan: String?
    let billingStatus: String?
    let billingProvider: String?
    let seatLimit: Int?
    let locationLimit: Int?
    let trialEndsAt: String?
    let currentPeriodEndsAt: String?
    let isActive: Bool?
    let effectivePermissions: [String]
    let canManagePlan: Bool?
    let logoUrl: String?
    let setupCompletedAt: String?
    let needsRegionConfirmation: Bool?
    let country: String?
    let clientLanguage: String?
    let offersHomeVisits: Bool?
    /// Open or not, and why — the server's word (WorkspaceAccess). Absent on an older server.
    let access: WorkspaceServerAccess?
    /// A smaller plan booked for the end of the paid period, and when it starts.
    let planPending: String?
    let planPendingAt: String?
    /// Whether a card is on file for the plan: false = a trial started with no card
    /// (when it ends the business moves to Free, or pauses); nil = unknown (an older server).
    let billingHasPaymentMethod: Bool?

    var id: String { clinicId }
}

struct ProviderLocation: Codable, Identifiable, Hashable {
    let id: String
    let clinicId: String?
    let name: String
    let isPrimary: Bool
    let status: String
    let sortOrder: Int?
    let timezone: String?
    let address: String?
    let phone: String?
    let email: String?
    let photoUrl: String?
    let availability: WorkspaceAvailability?
}

struct LocationPlan: Codable, Hashable {
    let allowsMultiple: Bool?
    let requiredPlan: String?
    let plan: String?
    let limit: Int?
    let used: Int?
    let paused: Int?
    let canAdd: Bool?
    let reason: String?
    let addonAvailable: Bool?
    let talkToSales: Bool?
}

struct ProviderLocationsResponse: Codable {
    let locations: [ProviderLocation]
    let memberLocationIds: [String]?
    let openShiftLocationIds: [String]?
    let plan: LocationPlan?
}

private struct StoreSettingsCurrency: Decodable { let currency: String? }

@MainActor
final class Workspace: ObservableObject {
    static let shared = Workspace()

    enum Phase: Equatable { case idle, loading, none, choosing, ready, failed(String) }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var workspaces: [ProviderWorkspace] = []
    @Published private(set) var current: ProviderWorkspace?
    @Published private(set) var locationsResponse: ProviderLocationsResponse?
    @Published private(set) var storedLocationId: String?
    @Published private(set) var currency: String = "MXN"
    /// Bumped whenever the business or the place changes: screens reload on it.
    @Published private(set) var scopeVersion = 0
    /// The paused business an owner or admin chose to read ("Ver en solo lectura").
    @Published private(set) var readOnlyClinicId: String?
    private var lastLockCheck: Date = .distantPast
    /// Counts the resets: a load begun before one (a sign-out) changes nothing when it ends.
    private var resets = 0

    init() {
        // A refusal saying the business is paused: read it again so the paused screen shows.
        NotificationCenter.default.addObserver(forName: .pawMiawWorkspaceLocked, object: nil, queue: .main) { _ in
            Task { @MainActor in await Workspace.shared.lockedRefusal() }
        }
    }

    static let allLocations = "all"

    // MARK: Permissions

    private var permissionSet: Set<String> { Set(current?.effectivePermissions ?? []) }

    func can(_ permission: Permission) -> Bool {
        if readOnly && !permission.isReadOnly { return false }
        return permissionSet.contains(permission.rawValue)
    }
    func canAll(_ permissions: Permission...) -> Bool { permissions.allSatisfy(can) }
    func canAny(_ permissions: Permission...) -> Bool { permissions.contains(where: can) }

    var moneyLevel: MoneyLevel { MoneyLevel.of(permissionSet) }
    var role: WorkspaceRole? { current?.role.flatMap(WorkspaceRole.init(rawValue:)) }
    var isOwnerOrAdmin: Bool { role == .owner || role == .admin }
    /// Works only with the pets given to them (the care role as it comes): the server keeps the change history,
    /// families' requests and visits to relocate from them (backend lib/patient-access.ts `onlyOwnCare`).
    var onlyOwnCare: Bool { !isOwnerOrAdmin && !canAny(.recordsView, .appointmentsAssignAnyone, .staysView, .hospitalView) }

    func offers(_ categories: BusinessCategory...) -> Bool {
        let enabled = Set(current?.enabledCategories ?? [])
        return categories.contains { enabled.contains($0.rawValue) }
    }

    var offersHomeVisits: Bool { current?.offersHomeVisits ?? false }
    /// Setup essentials not finished: the server refuses money, invitations and bookings.
    var inSetup: Bool { current != nil && current?.setupCompletedAt == nil }

    // MARK: Plan

    /// The plan has paused the business (the server's `access`).
    var isLocked: Bool { current.map { !WorkspaceAccess.isOpen($0) } ?? false }
    /// An owner or admin reading the paused business: every write is refused.
    var readOnly: Bool { isLocked && readOnlyClinicId != nil && readOnlyClinicId == current?.clinicId }

    func enterReadOnly() {
        guard let current, WorkspaceAccess.mayReadWhileLocked(current) else { return }
        readOnlyClinicId = current.clinicId
    }

    /// Back to the paused screen (why, and what to do).
    func leaveReadOnly() { readOnlyClinicId = nil }

    /// A request was refused because the business is paused while the app still showed it open.
    func lockedRefusal() async {
        guard phase == .ready, let current, WorkspaceAccess.isOpen(current) else { return }
        guard Date().timeIntervalSince(lastLockCheck) > 5 else { return }
        lastLockCheck = Date()
        await refresh()
    }

    // MARK: Locations

    var allLocations: [ProviderLocation] { locationsResponse?.locations ?? [] }

    var activeLocations: [ProviderLocation] {
        Self.sorted(allLocations.filter { $0.status == "active" })
    }

    /// Active places this member may choose from, primary first.
    var memberLocations: [ProviderLocation] {
        let active = activeLocations
        guard let ids = locationsResponse?.memberLocationIds, !ids.isEmpty else { return active }
        let theirs = active.filter { ids.contains($0.id) }
        return theirs.isEmpty ? active : theirs
    }

    /// The business has two or more active places.
    var multiLocation: Bool { activeLocations.count >= 2 }
    var canSeeAllLocations: Bool { multiLocation && isOwnerOrAdmin }
    /// "Todas las sedes" is chosen.
    var allLocationsChosen: Bool { canSeeAllLocations && storedLocationId == Self.allLocations }
    var canSwitchLocation: Bool { memberLocations.count >= 2 || canSeeAllLocations }

    var selectedLocation: ProviderLocation? {
        if let id = storedLocationId, id != Self.allLocations, let found = memberLocations.first(where: { $0.id == id }) { return found }
        return memberLocations.first
    }

    /// What location-scoped requests send: nil with one place, or with "Todas las sedes".
    var locationId: String? {
        if allLocationsChosen { return nil }
        return multiLocation ? selectedLocation?.id : nil
    }

    /// A business-wide list's filter value: the place, "all", or nothing with one place.
    var listLocationFilter: String? {
        guard multiLocation else { return nil }
        return allLocationsChosen ? Self.allLocations : selectedLocation?.id
    }

    /// The business's clock: the place's, else the workspace's.
    var timeZone: TimeZone {
        let id = (allLocationsChosen ? nil : (selectedLocation?.timezone ?? selectedLocation?.availability?.timezone))
            ?? current?.availability?.timezone
        return id.flatMap(TimeZone.init(identifier:)) ?? .current
    }

    func setLocation(_ id: String) {
        storedLocationId = id
        if let clinic = current?.clinicId { UserDefaults.standard.set(id, forKey: Self.locationKey(clinic)) }
        scopeVersion += 1
    }

    func setAllLocations() { setLocation(Self.allLocations) }

    /// Whether `id` is a place this member may work at, other than the one chosen.
    private func isAnotherLocation(_ id: String) -> Bool {
        (selectedLocation?.id != id || allLocationsChosen) && memberLocations.contains { $0.id == id }
    }

    /// The place a page opens at, when that isn't the one chosen (the register and the bills to charge of a notification).
    func locationChange(for route: ProviderRoute) -> String? {
        switch route {
        case .storeRegister(let id?) where (can(.salesSell) || moneyLevel >= .frontDesk) && isAnotherLocation(id): id
        case .invoicesToCharge(let id?) where moneyLevel >= .frontDesk && isAnotherLocation(id): id
        default: nil
        }
    }

    private static func locationKey(_ clinicId: String) -> String {
        if let data = UserDefaults.standard.data(forKey: "pawmiaw_negocios_user"),
           let user = try? JSONDecoder().decode(AuthUser.self, from: data),
           !user.id.isEmpty {
            return "pawmiaw_negocios_location_\(user.id)_\(clinicId)"
        }
        return "pawmiaw_negocios_location_\(clinicId)"
    }

    /// What a country's businesses start with, until their own settings load
    /// (the backend's `src/lib/country-defaults.ts`; anywhere else, US dollars).
    private static func startingCurrency(_ country: String?) -> String {
        let currencies = ["MX": "MXN", "US": "USD", "CO": "COP", "AR": "ARS", "CL": "CLP",
                          "PE": "PEN", "ES": "EUR", "GT": "GTQ", "CR": "CRC", "CA": "CAD"]
        guard let code = country?.nonEmpty else { return "MXN" }
        return currencies[code.uppercased()] ?? "USD"
    }

    static func sorted(_ locations: [ProviderLocation]) -> [ProviderLocation] {
        locations.sorted { a, b in
            if a.isPrimary != b.isPrimary { return a.isPrimary }
            if (a.sortOrder ?? 0) != (b.sortOrder ?? 0) { return (a.sortOrder ?? 0) < (b.sortOrder ?? 0) }
            return a.name.localizedCompare(b.name) == .orderedAscending
        }
    }

    // MARK: Loading

    /// Answers the error when the businesses couldn't load, for a screen that stays open and says so itself.
    @discardableResult
    func load(showLoading: Bool = true) async -> Error? {
        // Its own task: the splash takes away the screen that asked, and a new language redraws
        // them all, and either would cancel it halfway.
        await Task { await read(showLoading: showLoading) }.value
    }

    private func read(showLoading: Bool) async -> Error? {
        let started = resets
        if current == nil, showLoading { phase = .loading }
        do {
            let list: [ProviderWorkspace] = try await API.get("/provider-workspaces")
            let active: ProviderWorkspace? = try? await API.get("/provider-workspaces/active")
            guard started == resets else { return CancellationError() }
            workspaces = list
            let resolved = active ?? list.first(where: { $0.isActive == true }) ?? (list.count == 1 ? list[0] : nil)
            if list.isEmpty {
                current = nil
                phase = .none
            } else if let resolved {
                await enter(resolved)
            } else {
                phase = .choosing
            }
            return nil
        } catch {
            guard started == resets else { return CancellationError() }
            if current != nil {
                phase = .ready
            } else if showLoading {
                phase = .failed(errorText(error))
            }
            return error
        }
    }

    /// Re-reads the current business (permissions, plan) without leaving the screen.
    func refresh() async {
        guard let id = current?.clinicId else { return }
        if let list: [ProviderWorkspace] = try? await API.get("/provider-workspaces") {
            guard current?.clinicId == id, phase == .ready else { return }
            workspaces = list
            guard let updated = list.first(where: { $0.clinicId == id }) else {
                reset()
                await load()
                return
            }
            current = updated
            // Reopened: forget "read-only", so a later pause shows why first, not the tools.
            if updated.access?.open == true { readOnlyClinicId = nil }
        }
        await loadScope()
    }

    func openJoinedBusiness(_ joined: ProviderWorkspace) async {
        phase = .loading
        if let list: [ProviderWorkspace] = try? await API.get("/provider-workspaces") {
            workspaces = list
        } else if !workspaces.contains(where: { $0.id == joined.id }) {
            workspaces.append(joined)
        }
        await enter(workspaces.first(where: { $0.id == joined.id }) ?? joined)
    }

    func choose(_ workspace: ProviderWorkspace) async {
        phase = .loading
        do {
            let active: ProviderWorkspace? = try await API.post("/provider-workspaces/active", body: ["clinicId": workspace.clinicId, "organizationId": workspace.organizationId])
            await enter(active ?? workspace)
        } catch {
            phase = .failed(errorText(error))
        }
    }

    func leaveToChooser() {
        readOnlyClinicId = nil
        phase = workspaces.isEmpty ? .none : .choosing
    }

    private func enter(_ workspace: ProviderWorkspace) async {
        if current?.clinicId != workspace.clinicId {
            locationsResponse = nil
            currency = Self.startingCurrency(workspace.country)
        }
        current = workspace
        if workspace.access?.open == true { readOnlyClinicId = nil }
        storedLocationId = UserDefaults.standard.string(forKey: Self.locationKey(workspace.clinicId))
        await loadScope()
        // Signed out, or another business opened, meanwhile.
        guard current?.clinicId == workspace.clinicId else { return }
        scopeVersion += 1
        phase = .ready
    }

    private func loadScope() async {
        guard let clinicId = current?.clinicId else { return }
        async let locations: ProviderLocationsResponse? = try? await API.get("/provider-locations", query: ["includeArchived": "true"])
        async let settings: StoreSettingsCurrency? = try? await API.get("/provider-store/settings")
        let (updatedLocations, updatedSettings) = await (locations, settings)
        guard current?.clinicId == clinicId else { return }
        if let updatedLocations { locationsResponse = updatedLocations }
        if let code = updatedSettings?.currency?.nonEmpty { currency = code }
    }

    func reset() {
        resets += 1
        workspaces = []
        current = nil
        locationsResponse = nil
        storedLocationId = nil
        readOnlyClinicId = nil
        currency = "MXN"
        phase = .idle
    }
}
