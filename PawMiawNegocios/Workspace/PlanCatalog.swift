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
    /// The server's plan (`basic`, `pro`, `enterprise`).
    let plan: String
    /// The web's plans-page key (`starter`, `business`, `clinic`), also its `?plan=` value.
    let key: String
    /// The web's USD list price a month. The App Store's price replaces it.
    let monthly: Int
    /// The web's USD list price a year (ten months). The App Store's price replaces it.
    let annual: Int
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
            plan: "enterprise", key: "clinic", monthly: 249, annual: 2490, seats: 30, locations: 4,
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

    /// The plans with more room than `plan` for people, or for locations.
    static func bigger(than plan: String?, locations: Bool = false) -> [PlanCatalogEntry] {
        guard let now = entry(plan: plan) else { return plans.filter { locations ? $0.locations > 1 : true } }
        return plans.filter { locations ? $0.locations > now.locations : $0.seats > now.seats }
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
