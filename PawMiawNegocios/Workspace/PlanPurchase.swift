//
//  PlanPurchase.swift
//  PawMiawNegocios
//
//  Buying a plan in the App Store. The server says first whether it can be bought and
//  who the purchase belongs to (`POST /provider-subscriptions/store/prepare`: the
//  business, never the person: RevenueCat's App User ID is the organization's id), the
//  App Store charges it through RevenueCat, and the server then reads it from
//  RevenueCat (`POST …/store/sync`; its webhook repeats it). The app never decides that
//  a business is paid. Prices are the App Store's; the catalog's list prices show only
//  until it answers.
//
//  The public key comes from the server's offer, so the stores open without a new
//  build. A DEBUG build pointed at the lab (scripts/flow-lab in the backend) meets its
//  pretend store instead: same steps, no App Store.
//

import RevenueCat
import StoreKit
import UIKit

@MainActor
enum PlanPurchase {
    enum Outcome: Equatable {
        case bought
        /// Paid, and the server hasn't been able to read it yet.
        case settling
        /// Someone has to approve it (Ask to Buy).
        case waiting
        case cancelled
    }

    struct Failure: LocalizedError {
        let text: String
        var errorDescription: String? { text }
    }

    private struct Prepared: Decodable {
        let appUserId: String
        let appleProductId: String
    }

    private struct Synced: Decodable {
        let result: String
        /// The plan the store has now, and whether it runs.
        let plan: String?
        let open: Bool?
    }

    // MARK: Prices

    /// Each product's price as the App Store writes it ("$99.00", "MX$1,999.00").
    static func prices(_ offer: PlanOffer) async -> [String: String] {
        guard let key = offer.payments.appStore?.publicKey, !isPretend(key) else { return [:] }
        let products = (try? await Product.products(for: offer.plans.map(\.appleProductId))) ?? []
        return Dictionary(products.map { ($0.id, $0.displayPrice) }) { first, _ in first }
    }

    // MARK: Paywalls

    /// Each plan's paywall (PlanPaywall.swift), by the plan's key: the RevenueCat offering of the same name, once its paywall is published.
    static func paywalls(_ offer: PlanOffer, organizationId: String) async -> [String: Offering] {
        guard let key = offer.payments.appStore?.publicKey, !isPretend(key) else { return [:] }
        do {
            try await identify(key, as: organizationId)
            Purchases.shared.overridePreferredUILocale(LocalizationManager.shared.currentLanguage.rawValue == "es" ? "es_MX" : "en_US")
            let all = try await Purchases.shared.offerings().all
            return all.filter { key, offering in PlanCatalog.plans.contains { $0.key == key } && offering.hasPaywall && !offering.availablePackages.isEmpty }
        } catch { return [:] }
    }

    // MARK: Buying

    /// `atRenewal`: a smaller plan, or another cycle, starts when the paid time ends, so today's plan is the right answer.
    static func buy(plan: String, cycle: PlanCycle, offer: PlanOffer, newWorkspace: Bool = false, atRenewal: Bool = false) async throws -> Outcome {
        let bought = atRenewal ? nil : plan
        guard let key = offer.payments.appStore?.publicKey else { throw Failure(text: L("Plans can’t be bought in the app yet. We’re finishing it.")) }
        let prepared: Prepared = try await API.post("/provider-subscriptions/store/prepare",
                                                    body: ["store": "app_store", "plan": plan, "cycle": cycle.rawValue, "newWorkspace": newWorkspace])
        #if DEBUG
        if isPretend(key) {
            try await pretend(prepared)
            return await settle(bought) ? .bought : .settling
        }
        #endif
        try await identify(key, as: prepared.appUserId)
        guard let product = await Purchases.shared.products([prepared.appleProductId]).first else {
            throw Failure(text: L("The App Store didn’t answer. Try again in a moment."))
        }
        do {
            let result = try await Purchases.shared.purchase(product: product)
            if result.userCancelled { return .cancelled }
        } catch let error as RevenueCat.ErrorCode {
            switch error {
            case .purchaseCancelledError: return .cancelled
            case .paymentPendingError: return .waiting
            case .receiptAlreadyInUseError, .productAlreadyPurchasedError:
                throw Failure(text: L("This Apple ID already pays for another business. Use the Apple ID of this one, or write to us."))
            case .purchaseNotAllowedError:
                throw Failure(text: L("Purchases aren’t allowed on this device. Check Screen Time, then try again."))
            case .networkError, .offlineConnectionError:
                throw Failure(text: L("No connection with the App Store. Try again."))
            default:
                throw Failure(text: error.localizedDescription)
            }
        }
        return await settle(bought) ? .bought : .settling
    }

    /// "Restore purchases": what this Apple ID already pays for this business.
    static func restore(_ offer: PlanOffer, organizationId: String) async throws -> Bool {
        guard let key = offer.payments.appStore?.publicKey else { return false }
        if !isPretend(key) {
            try await identify(key, as: organizationId)
            _ = try await Purchases.shared.restorePurchases()
        }
        return try await sync()
    }

    /// The store's own page, where a plan is changed or cancelled and its card kept.
    static func manage() {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        Task {
            do {
                guard let scene else { throw CancellationError() }
                try await AppStore.showManageSubscriptions(in: scene)
                await WorkspaceAccess.askStore()
                await Workspace.shared.refresh()
            } catch {
                if let url = URL(string: "https://apps.apple.com/account/subscriptions") { await UIApplication.shared.open(url) }
            }
        }
    }

    /// RevenueCat listens from the start for a purchase approved later (Ask to Buy); only for whoever pays.
    static func listen(_ offer: PlanOffer, organizationId: String) async {
        guard let key = offer.payments.appStore?.publicKey, !isPretend(key) else { return }
        try? await identify(key, as: organizationId)
    }

    private static func identify(_ key: String, as organizationId: String) async throws {
        if !Purchases.isConfigured {
            Purchases.configure(with: Configuration.Builder(withAPIKey: key).with(appUserID: organizationId).build())
        } else if Purchases.shared.appUserID != organizationId {
            _ = try await Purchases.shared.logIn(organizationId)
        }
        // Never charge one business for another.
        guard Purchases.shared.appUserID == organizationId else { throw Failure(text: L("The App Store didn’t answer. Try again in a moment.")) }
    }

    /// The server reads the purchase; a store that answers late is asked a few times.
    private static func settle(_ plan: String?) async -> Bool {
        for wait in [0, 1, 2, 4] {
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if (try? await sync(plan)) == true { return true }
        }
        return false
    }

    /// True once the business is on a plan that runs; on `plan`, when it was just bought (the store may still answer with the one before).
    static func sync(_ plan: String? = nil) async throws -> Bool {
        let answer: Synced = try await API.post("/provider-subscriptions/store/sync")
        return answer.result == "applied" && answer.open != false && (plan == nil || answer.plan == plan)
    }

    // MARK: The lab's pretend store

    static func isPretend(_ key: String) -> Bool {
        #if DEBUG
        return key == "appl_pretend"
        #else
        return false
        #endif
    }

    #if DEBUG
    private static func pretend(_ prepared: Prepared) async throws {
        var request = URLRequest(url: APIConfig.origin.appendingPathComponent("pretend/buy"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["appUserId": prepared.appUserId, "store": "app_store", "productId": prepared.appleProductId])
        _ = try await APIConfig.urlSession.data(for: request)
    }
    #endif
}
