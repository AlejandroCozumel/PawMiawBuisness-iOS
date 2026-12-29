//
//  PlanOffer.swift
//  PawMiawNegocios
//
//  What a business may be offered, and how it can pay: the server's one answer
//  (`GET /provider-subscriptions/offer`; paw-miaw-backend src/lib/provider-trial.ts,
//  PawMiawIos docs/plans.md). The free days (how many, and whether this person still
//  has them), whether Free is open to them, the card Home shows, the files used, and
//  the stores that can sell a plan with the products they sell.
//

import Foundation

struct PlanOffer: Decodable, Equatable {
    struct Trial: Decodable, Equatable {
        let days: Int
        /// The free days are still this person's to start (one per person, never a second time).
        let eligible: Bool
    }

    struct Free: Decodable, Equatable {
        /// False for someone who already has a business on Free.
        let available: Bool
    }

    struct Storage: Decodable, Equatable {
        let usedBytes: Double
        let limitBytes: Double?
        let nearlyFull: Bool
        let photoBytes: Double?
        let documentBytes: Double?
    }

    struct Channel: Decodable, Equatable { let publicKey: String }

    struct Payments: Decodable, Equatable {
        let web: Bool
        /// Nil until the App Store's products are connected: nothing can be bought here yet.
        let appStore: Channel?
    }

    struct Product: Decodable, Equatable {
        let plan: String
        let cycle: String
        let appleProductId: String
        let listPriceInCents: Int
    }

    let trial: Trial
    let free: Free
    /// `team` or `storage`: the card Home shows, or nil.
    let card: String?
    let storage: Storage?
    let payments: Payments
    let plans: [Product]

    func product(_ plan: String, _ cycle: PlanCycle) -> Product? { plans.first { $0.plan == plan && $0.cycle == cycle.rawValue } }

    /// The last answer for each business, so a page opened again starts with it.
    @MainActor private static var last: [String: PlanOffer] = [:]
    @MainActor static func known(newWorkspace: Bool = false) -> PlanOffer? { last[key(newWorkspace)] }
    @MainActor private static func key(_ newWorkspace: Bool) -> String {
        newWorkspace ? "new" : Workspace.shared.current?.clinicId ?? "new"
    }

    @MainActor static func read(newWorkspace: Bool = false) async throws -> PlanOffer {
        let key = key(newWorkspace)
        let offer: PlanOffer = try await API.get("/provider-subscriptions/offer", query: ["newWorkspace": newWorkspace ? "true" : nil])
        last[key] = offer
        return offer
    }

    /// Home's card closed: the server keeps it away for a month, on every device.
    static func dismiss(_ card: String) async throws {
        let _: EmptyResponse = try await API.post("/provider-subscriptions/offer/dismiss", body: ["card": card])
    }

    // MARK: The free days

    struct TrialAnswer: Decodable {
        let trialEndsAt: String?
        let workspace: ProviderWorkspace?
    }

    /// Starts the free days on a plan. Nothing is asked for: no card, no store.
    static func startTrial(plan: String, newWorkspace: Bool = false) async throws -> TrialAnswer {
        try await API.post("/provider-subscriptions/trial", body: ["plan": plan, "newWorkspace": newWorkspace])
    }
}
