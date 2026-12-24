//
//  CashStoreCheckout.swift
//  PawMiawNegocios
//
//  The Store's counter with a sale another screen sent here already filled in
//  (web: provider.store.tsx with `?client&pet&rx` from the Pharmacy, or
//  `?client&checkout` from a bill or a visit): the client and pet chosen, a
//  hand-over's medicines in the sale against their prescription lines, or the
//  bills to charge selected with room for products from the shelf. Once it is
//  charged and the receipt closed, it goes back to the screen that sent it.
//

import SwiftUI

struct StoreCheckoutScreen: View {
    let prefill: StorePrefill

    var body: some View {
        // A drawer over the screen that sent the sale, with its own stack (the register opens in it).
        DrawerPage(title: L("Charge")) { RequireLocation { CashCheckoutPage(prefill: prefill) } }
    }
}

private struct CashCheckoutPage: View {
    let prefill: StorePrefill
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dismiss) private var dismiss
    @StateObject private var device = CashDeviceRegister()
    @StateObject private var cartBar = CashCartBarState()
    @State private var settings: CashStoreSettings?
    @State private var settingsError: String?
    @State private var registerShown = false

    private var what: String {
        if !prefill.lines.isEmpty || prefill.prescriptionId != nil { return L("The prescription’s medicines are in the sale, each against its prescription line. Stock, the prescription and the receipt follow the sale.") }
        if prefill.invoiceId != nil || prefill.appointmentId != nil { return L("The bill is selected: add anything else from the counter and charge it all at once.") }
        return L("Sell at the counter — stock, tax and the receipt take care of themselves.")
    }

    var body: some View {
        Group {
            if !workspace.can(.salesSell) {
                PageScroll { NoAccessState(message: L("Ask the workspace owner to let your role sell.")) }
            } else {
                PageScroll(maxWidth: 1180) {
                    // The Store's own header, on the Sell tab: the register at this device at the top.
                    ModuleHeader(icon: "shopping-cart", title: L("Store"), subtitle: what, storageKey: "store-checkout") {
                        if let register = device.register {
                            if device.registers.count > 1 {
                                Menu {
                                    ForEach(device.registers) { entry in
                                        Button { device.choose(entry.id) } label: {
                                            if entry.id == register.id { GlyphLabel(entry.name, icon: "check") } else { Text(entry.name) }
                                        }
                                    }
                                } label: {
                                    FilterMenuLabel(title: register.name)
                                }
                                .accessibilityLabel(L("Register at this device"))
                            }
                            Button { registerShown = true } label: {
                                CashRegisterStatusChip(register: register, stale: device.stale)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if let settings {
                        CashCounter(settings: settings, device: device, cartBar: cartBar, openRegister: { registerShown = true }, prefill: prefill, onCharged: {
                            announceDataChanged()
                            dismiss()
                        })
                    } else if let settingsError {
                        ErrorState(message: settingsError) { await load() }
                    } else {
                        LoadingState()
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if sizeClass != .regular, cartBar.isVisible {
                        CashStickyCartBar(state: cartBar)
                    }
                }
                .modifier(CashKeepsRegister(device: device))
                // A sale under way isn't lost to a swipe: Close leaves it.
                .interactiveDismissDisabled(cartBar.itemCount > 0)
                .task { await load() }
                .navigationDestination(isPresented: $registerShown) {
                    PageScroll(maxWidth: 980) {
                        ModuleHeader(icon: "wallet", title: L("Register"), subtitle: device.register?.name, storageKey: "store-register")
                        CashRegisterTab(device: device)
                    }
                    .providerPage(L("Register"))
                }
            }
        }
    }

    private func load() async {
        guard settings == nil else { return }
        do {
            settings = try await API.get("/provider-store/settings")
            settingsError = nil
        } catch {
            settingsError = errorText(error)
        }
    }
}

// MARK: - A hand-over read from its prescription

/// What a signed prescription hands over now: each line sold through the Catalog
/// with its next fill (web: prescription-view-sheet.tsx `prescriptionHandOver`).
enum CashHandOver {
    struct Loaded { let clientId: String; let petId: String; let lines: [StorePrefill.Line] }

    private struct Prescription: Decodable {
        struct Fill: Decodable { let remaining: Int? }
        struct Product: Decodable { let active: Bool? }
        struct Item: Decodable {
            let id: String
            let catalogItemId: String?
            let product: Product?
            let fill: Fill?
            let nextFill: Int?
            let handOverBlock: String?
        }
        let providerClientId: String
        let providerClientPetId: String
        let status: String?
        let items: [Item]?
    }

    static func load(_ prescriptionId: String) async throws -> Loaded {
        let rx: Prescription = try await API.get("/provider-prescriptions/\(prescriptionId)")
        let lines: [StorePrefill.Line] = (rx.items ?? []).compactMap { item in
            let catalog = item.product?.active == false ? nil : item.catalogItemId
            let quantity = item.nextFill ?? 0
            guard item.handOverBlock == nil, let catalog, quantity > 0 else { return nil }
            return StorePrefill.Line(catalogItemId: catalog, quantity: Double(quantity), prescriptionItemId: item.id)
        }
        return Loaded(clientId: rx.providerClientId, petId: rx.providerClientPetId, lines: lines)
    }
}

// MARK: - A code on more than one product

struct CashAmbiguousCode: Identifiable {
    let id = UUID()
    let code: String
    let products: [CashProduct]
}

/// "¿Qué producto es?": a code saved on two products; the person says which is being sold.
struct CashAmbiguousCodeSheet: View {
    let found: CashAmbiguousCode
    let onChoose: (CashProduct) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ProviderModal(title: L("Which product is it?"), subtitle: LF("The code %@ is on %d products. Choose the one being sold.", found.code, found.products.count), systemImage: "scan-barcode", accent: .mango) {
            // One of several: a tap sells that one.
            FormChoices(options: found.products.map { product in
                OptionCard(product.id, title: product.name, description: product.sku?.nonEmpty, icon: "package", hue: .peach,
                           footer: product.unitAmount > 0 ? cashMoney(product.unitAmount, product.currency) : L("No price"))
            }, selection: Binding<String?>(get: { nil }, set: { id in
                guard let product = found.products.first(where: { $0.id == id }) else { return }
                dismiss()
                onChoose(product)
            }), stacked: true)
            FormNotice(message: L("Give each product its own barcode in the Catalog so a scan finds one."))
        }
        .presentationDetents([.medium, .large])
    }
}
