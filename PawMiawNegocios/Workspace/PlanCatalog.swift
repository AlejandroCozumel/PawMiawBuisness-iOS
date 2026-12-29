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
//  card and no end date) is `freePlan`. The server enforces
//  every limit.
//
//  Clínica is monthly here. What only the web sells (Clínica by the year, a custom
//  quote) is never mentioned in the app, and nothing here sends anyone to buy it there.
//
//  The amounts below are the web catalog's list prices in USD, shown until the
//  App Store answers with its own (PlanPurchase.prices).
//

import SwiftUI

/// Monthly or annual (annual is ten months).
enum PlanCycle: String, CaseIterable, Hashable {
    case monthly, annual
}

/// One self-serve plan.
struct PlanCatalogEntry: Identifiable, Hashable {
    /// The server's plan (`basic`, `pro`, `clinic`).
    let plan: String
    /// The web's plans-page key (`starter`, `business`, `clinic`), also its `?plan=` value.
    let key: String
    /// The web's USD list price a month. The App Store's price replaces it.
    let monthly: Int
    /// The web's USD list price a year (ten months). The App Store's price replaces it.
    let annual: Int
    /// The App Store sells it by the month only.
    var monthlyOnly = false
    let seats: Int
    let locations: Int

    /// English keys, translated where shown.
    let summary: String
    let badge: String
    let description: String
    let highlights: [String]

    var id: String { key }

    var name: String { WorkspaceAccess.planName(plan) ?? key }

    /// Its mark wherever the plans are listed.
    var icon: String {
        switch key {
        case "starter": "sparkles"
        case "business": "users-round"
        default: "badge-check"
        }
    }

    var hue: Hue {
        switch key {
        case "starter": .mint
        case "business": .lavender
        default: .sky
        }
    }

    var accent: Color {
        switch key {
        case "starter": Theme.lime
        case "business": Theme.aqua
        default: Theme.pink
        }
    }

    /// How it is paid when `cycle` is the one asked for.
    func sold(_ cycle: PlanCycle) -> PlanCycle { monthlyOnly ? .monthly : cycle }

    /// The list price for a cycle, in whole USD.
    func price(_ cycle: PlanCycle) -> Int { cycle == .annual ? annual : monthly }

    /// What a year costs paid monthly, less the annual price: two months.
    var annualSavings: Int { monthly * 12 - annual }

    /// The annual price spread over twelve months.
    var annualPerMonth: Int { Int((Double(annual) / 12).rounded()) }
}

enum PlanCatalog {
    /// List prices (web provider-plan-catalog.ts): the App Store's are shown instead once it answers.
    static let plans: [PlanCatalogEntry] = [
        PlanCatalogEntry(
            plan: "basic", key: "starter", monthly: 19, annual: 190, seats: 3, locations: 1,
            summary: "3 people, 1 location",
            badge: "Small team",
            description: "For up to 3 people at one place: clients, pets, appointments, notes and invoices together.",
            highlights: ["Olfato AI", "Your own brand on what you send"]
        ),
        PlanCatalogEntry(
            plan: "pro", key: "business", monthly: 99, annual: 990, seats: 10, locations: 2,
            summary: "10 people, 2 locations",
            badge: "Care team",
            description: "For care teams — groomers, walkers, sitters, daycare and boarding — sharing one workspace.",
            highlights: ["Olfato AI", "Your own brand on what you send", "Roles and permissions for each person"]
        ),
        PlanCatalogEntry(
            plan: "clinic", key: "clinic", monthly: 199, annual: 1990, monthlyOnly: true, seats: 30, locations: 4,
            summary: "30 people, 4 locations",
            badge: "Veterinary",
            description: "For veterinary clinics with several vets or branches, and room to grow.",
            highlights: ["Everything in Business", "Hospital and prescriptions across locations"]
        ),
    ]

    /// The card that stands out.
    static let featuredKey = "business"

    /// The Free plan (`free`): no price, no card, no end date. Chosen with
    /// `POST /provider-subscriptions/free`: a tile of the plans (PlansScreen), and the paused
    /// screen's "Continue on Free".
    static let freePlan = (plan: "free", seats: 1, locations: 1, storageGB: 1, summary: "1 person, 1 location",
                           highlights: ["Your calendar, clients and payments", "1 GB for files"])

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

    /// The plans with more room than `plan` for people, or for locations; `over`: more than the
    /// business already has (a plan paid on the web can hold more than its own).
    static func bigger(than plan: String?, locations: Bool = false, over limit: Int? = nil) -> [PlanCatalogEntry] {
        let now = entry(plan: plan)
        let floor = max(limit ?? 0, (locations ? now?.locations ?? 1 : now?.seats) ?? 0)
        return plans.filter { (locations ? $0.locations : $0.seats) > floor }
    }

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
