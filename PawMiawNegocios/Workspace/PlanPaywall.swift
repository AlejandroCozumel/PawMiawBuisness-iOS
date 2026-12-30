//
//  PlanPaywall.swift
//  PawMiawNegocios
//
//  One plan's paywall, drawn in RevenueCat (offerings `starter`, `business` and `clinic`):
//  its picture, what it includes, and paying by the month or the year. It is only the
//  screen: its button and its "Restore purchases" are answered by the app
//  (PlanPurchase), so the server still says first whether the plan can be bought and
//  for which business. A plan with no published paywall is bought from the plans page.
//

import RevenueCat
import RevenueCatUI
import SwiftUI

struct PlanPaywall: View {
    /// What it opens with.
    struct Item: Identifiable {
        let plan: PlanCatalogEntry
        let offering: Offering
        var id: String { plan.key }
    }

    let item: Item
    let onBuy: (PlanCycle) -> Void
    let onRestore: () -> Void
    let onClose: () -> Void

    var body: some View {
        PaywallView(offering: item.offering)
            .onPurchaseInitiated { package, resume in
                let cycle: PlanCycle = package.packageType == .annual ? .annual : .monthly
                Task { @MainActor in
                    resume(shouldProceed: false)
                    onBuy(cycle)
                }
            }
            .onRestoreInitiated { resume in
                Task { @MainActor in
                    resume(shouldProceed: false)
                    onRestore()
                }
            }
            .onRequestedDismissal { onClose() }
    }
}
