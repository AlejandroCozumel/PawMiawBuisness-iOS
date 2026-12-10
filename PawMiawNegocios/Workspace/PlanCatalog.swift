//
//  PlanCatalog.swift
//  PawMiawNegocios
//
//  The business plans as the app shows them: Starter, Business and Clínica,
//  what each includes, and their prices — the web's table
//  (pawmiaw-web src/lib/provider-plan-catalog.ts, its words in
//  provider-plans-copy.ts; PawMiawIos docs/plans.md). Every plan has the
//  whole workspace: the paid plans differ in locations and users, and the
//  Free plan (`free`: 1 user, 1 location, 1 GB of files, no Olfato AI, no
//  card and no end date) is not sold here (`freePlan`). The server enforces
//  every limit.
//
//  PLACEHOLDER PRICES. The amounts below are the web catalog's list prices in
//  USD, copied by hand. The real App Store prices (localized, from StoreKit)
//  replace them once the in-app purchase exists; until then the purchase
//  itself happens in the web's checkout (`PlanPurchase.start`).
//

import SwiftUI

/// Monthly or annual (annual is ten months).
enum PlanCycle: String, CaseIterable, Hashable {
    case monthly, annual
}

/// One self-serve plan.
struct PlanCatalogEntry: Identifiable, Hashable {
    /// The server's plan (`basic`, `pro`, `enterprise`).
    let plan: String
    /// The web's plans-page key (`starter`, `business`, `clinic`), also its `?plan=` value.
    let key: String
    /// PLACEHOLDER: the web's USD list price a month. The App Store's price replaces it.
    let monthly: Int
    /// PLACEHOLDER: the web's USD list price a year (ten months). The App Store's price replaces it.
    let annual: Int
    let seats: Int
    let locations: Int
    /// Most active locations with add-ons; past it is Enterprise.
    let selfServeMaxLocations: Int
    /// English keys, translated where shown.
    let summary: String
    let badge: String
    let description: String
    let highlights: [String]

    var id: String { key }

    var name: String { WorkspaceAccess.planName(plan) ?? key }

    var accent: Color {
        switch key {
        case "starter": Theme.lime
        case "business": Theme.aqua
        default: Theme.pink
        }
    }

    /// PLACEHOLDER: the price for a cycle, in whole USD.
    func price(_ cycle: PlanCycle) -> Int { cycle == .annual ? annual : monthly }

    /// What a year costs paid monthly, less the annual price: two months.
    var annualSavings: Int { monthly * 12 - annual }

    /// The annual price spread over twelve months.
    var annualPerMonth: Int { Int((Double(annual) / 12).rounded()) }
}

enum PlanCatalog {
    /// PLACEHOLDER PRICES (web provider-plan-catalog.ts): replaced by the App Store's.
    static let plans: [PlanCatalogEntry] = [
        PlanCatalogEntry(
            plan: "basic", key: "starter", monthly: 19, annual: 190, seats: 3, locations: 1, selfServeMaxLocations: 1,
            summary: "1 location · 3 users",
            badge: "Small team",
            description: "For up to 3 people at one place: clients, pets, appointments, notes and invoices together.",
            highlights: ["Up to 3 people, one location", "The whole workspace for a small team", "Move up to Business when your team grows"]
        ),
        PlanCatalogEntry(
            plan: "pro", key: "business", monthly: 99, annual: 990, seats: 10, locations: 2, selfServeMaxLocations: 4,
            summary: "2 locations · 10 users · extra locations",
            badge: "Care team",
            description: "For care teams — groomers, walkers, sitters, daycare and boarding — sharing one workspace.",
            highlights: ["Roles and permissions for each person", "Extra locations, up to 4 in total", "Extra users in packs of 5"]
        ),
        PlanCatalogEntry(
            plan: "enterprise", key: "clinic", monthly: 249, annual: 2490, seats: 30, locations: 4, selfServeMaxLocations: 10,
            summary: "4 locations · 30 users",
            badge: "Veterinary",
            description: "For veterinary clinics with several vets or branches, and room to grow.",
            highlights: ["Chart, hospital and prescriptions across branches", "Extra locations, up to 10 in total", "Extra users in packs of 10"]
        ),
    ]

    /// The card that stands out.
    static let featuredKey = "business"

    /// The Free plan (`free`): no price, no card, no end date. Chosen with
    /// `POST /provider-subscriptions/free` (the paused screen's "Continue on Free"); the
    /// web's plans page shows it as a card, the app's plans screen not yet (PlansScreen).
    static let freePlan = (plan: "free", seats: 1, locations: 1, storageGB: 1, summary: "1 user · 1 location · 1 GB")

    /// Enterprise is a quote, never a purchase.
    static let enterprise = (
        summary: "More than 10 locations or 100 users",
        badge: "Groups and chains",
        description: "For groups, franchises, hospitals, and multi-location operations.",
        highlights: ["Plan sized for your locations and team", "Migration and onboarding review", "Support terms agreed in your quote"]
    )

    /// What every plan has, whatever its size.
    static let everyPlanIncludes = [
        "Schedule and booking requests",
        "Clients, pets and records",
        "Clinical chart and prescriptions",
        "Invoices, payments and store",
        "Boarding, daycare and hospital",
        "Reminders and follow-ups",
        "Links to family profiles",
    ]

    static func entry(plan: String?) -> PlanCatalogEntry? { plans.first { $0.plan == plan } }

    /// "$1,990": the viewer's number format; the unit always says USD.
    static func usd(_ amount: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.maximumFractionDigits = 0
        f.locale = Locale(identifier: LocalizationManager.shared.currentLanguage.rawValue == "es" ? "es_MX" : "en_US")
        return "$" + (f.string(from: NSNumber(value: amount)) ?? String(amount))
    }
}

/// Buying a plan: the one way in, so the store purchase can replace it in one place.
@MainActor
enum PlanPurchase {
    // TODO: StoreKit / RevenueCat — buy the plan in the app (App Store prices, the
    // purchase, restore) once the server's Apple path for business plans opens. Today
    // the server refuses it, so this opens the web's checkout in Safari with the plan
    // and the cycle chosen; the app checks the workspace again when the person comes back.

    /// Opens the purchase for a plan and a cycle.
    static func start(plan: PlanCatalogEntry, cycle: PlanCycle, openURL: OpenURLAction) {
        openURL(checkoutURL(plan: plan, cycle: cycle))
    }

    /// `<web>/provider?plan=<key>&billing=<cycle>`: the web's plans page with the plan marked and
    /// the cycle chosen (pawmiaw-web lib/provider-plan-selection.ts reads the card keys —
    /// starter, business, clinic — and ignores any other value).
    static func checkoutURL(plan: PlanCatalogEntry, cycle: PlanCycle) -> URL {
        var components = URLComponents(url: APIConfig.webOrigin.appendingPathComponent("provider"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "plan", value: plan.key), URLQueryItem(name: "billing", value: cycle.rawValue)]
        return components?.url ?? APIConfig.webOrigin.appendingPathComponent("provider")
    }

    /// Enterprise: the public business page, where the team is contacted.
    static var salesURL: URL { APIConfig.webOrigin.appendingPathComponent("providers") }
}
