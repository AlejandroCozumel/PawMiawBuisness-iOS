//
//  CashCounter.swift
//  PawMiawNegocios
//
//  The counter (web: store/store-pos.tsx, store-customer.tsx, payment-step.tsx):
//  find what is bought, say who buys it (a walk-in or a client and their pet),
//  pick the client's open bills to pay with it, take the money however it
//  comes and hand over the receipt. Stock, tax and the folio are the server's.
//  A code is scanned with the camera, typed, or sent by a USB/Bluetooth
//  scanner into the search field (Return); a card's pencil fixes its name,
//  price, tax, barcode and count without leaving the counter. Another screen
//  can send a sale here already filled in (`StorePrefill`): a Pharmacy
//  hand-over, a bill to charge with products, a client.
//

import SwiftUI

struct CashCartLine: Identifiable, Equatable {
    var product: CashProduct
    var quantity: Int
    /// A price typed at the counter; nil keeps the catalog's.
    var unitAmount: Int?
    var prescriptionItemId: String?
    var reason: String = ""

    var id: String { product.catalogItemId }
    var unit: Int { unitAmount ?? product.unitAmount }
    /// Priced below the catalog's: it needs its why.
    var lowered: Bool { unit < product.unitAmount }
}

/// The counter's arithmetic (the server's `store-rules.ts`): the ticket discount
/// shared over the lines by weight, tax inside or on top of the prices.
enum CashSaleMath {
    struct Totals { var lines: [Int]; var gross: Int; var discount: Int; var tax: Int; var total: Int }

    static func share(_ amount: Int, _ weights: [Int]) -> [Int] {
        let total = weights.reduce(0) { $0 + max(0, $1) }
        guard amount > 0, total > 0 else { return weights.map { _ in 0 } }
        let exact = weights.map { Double(max(0, $0)) * Double(amount) / Double(total) }
        var floors = exact.map { Int($0.rounded(.down)) }
        var left = amount - floors.reduce(0, +)
        let order = exact.enumerated().sorted { ($0.element - Double(floors[$0.offset])) > ($1.element - Double(floors[$1.offset])) }.map(\.offset)
        for index in order where left > 0 { floors[index] += 1; left -= 1 }
        return floors
    }

    static func totals(_ lines: [CashCartLine], ticketDiscount: Int, pricesIncludeTax: Bool) -> Totals {
        let gross = lines.map { max(0, $0.quantity) * max(0, $0.unit) }
        let pool = gross.reduce(0, +)
        let shares = share(min(pool, max(0, ticketDiscount)), gross)
        var lineTotals: [Int] = []
        var tax = 0, discount = 0, total = 0
        for (index, line) in lines.enumerated() {
            let after = gross[index] - shares[index]
            let rate = line.product.rate
            let lineTax: Int
            let lineTotal: Int
            if pricesIncludeTax {
                lineTax = rate > 0 && after > 0 ? Int((Double(after * rate) / Double(10_000 + rate)).rounded()) : 0
                lineTotal = after
            } else {
                lineTax = rate > 0 ? Int((Double(after * rate) / 10_000).rounded()) : 0
                lineTotal = after + lineTax
            }
            lineTotals.append(lineTotal)
            tax += lineTax; discount += shares[index]; total += lineTotal
        }
        return Totals(lines: lineTotals, gross: pool, discount: discount, tax: tax, total: total)
    }
}

/// What a finished charge leaves: the sale's receipt and each bill settled with it.
struct CashChargeDone: Identifiable {
    let id = UUID()
    var sale: CashSale?
    var checkout: CashCheckoutResult?
    var stockMoved: Bool
    /// Where the receipt went, and the client's own email (to send it now or again).
    var emailedTo: String? = nil
    var clientEmail: String? = nil
}

/// Shared state for the phone's sticky bottom cart bar (`StoreScreen` and `StoreCheckoutScreen`).
@MainActor
final class CashCartBarState: ObservableObject {
    @Published var countLabel: String = ""
    @Published var itemsPreview: String = ""
    @Published var totalText: String = ""
    @Published var itemCount: Int = 0
    @Published var isVisible: Bool = false
    /// The sale is beside the products, so no bar is needed.
    @Published var isBeside: Bool = false
    var openDrawer: () -> Void = {}
}

/// Header chip showing whether today's register is open, closed, or still open from an earlier day.
struct CashRegisterStatusChip: View {
    let register: CashRegister
    let stale: Bool

    var body: some View {
        if register.openSessionId != nil && stale {
            Chip(
                text: LF("%@ · close previous day", register.name),
                tone: .warn,
                icon: "triangle-alert",
                size: .header
            )
        } else if register.openSessionId != nil {
            Chip(
                text: LF("%@ open", register.name),
                tone: .custom(ProviderState.done.color),
                icon: "lock-open",
                percent: 16,
                ink: Theme.inkStrong,
                border: 60,
                size: .header
            )
        } else {
            Chip(
                text: LF("%@ closed", register.name),
                tone: .muted,
                icon: "lock",
                percent: 16,
                ink: Theme.inkSoft,
                border: 60,
                size: .header
            )
        }
    }
}

/// Sticky bottom checkout bar on iPhone: shows item count, summary, total, and opens the checkout drawer.
struct CashStickyCartBar: View {
    @ObservedObject var state: CashCartBarState

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: state.openDrawer) {
                    HStack(spacing: 12) {
                        ZStack(alignment: .topTrailing) {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .fill(Theme.wash(Theme.blue, 14))
                                .frame(width: 42, height: 42)
                                .overlay {
                                    Glyph("shopping-cart", size: 18).foregroundStyle(Theme.blue)
                                }
                            CountBadge(count: state.itemCount, color: Theme.blue)
                                .offset(x: 6, y: -6)
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text([state.countLabel, state.itemsPreview].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Theme.text(12.5, weight: .bold))
                                .foregroundStyle(Theme.inkSoft)
                                .lineLimit(1)
                            Text(state.totalText)
                                .font(.brandHeading(20, relativeTo: .title3))
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkStrong)
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(state.countLabel), \(state.totalText)")

                PMButton(L("Checkout"), systemImage: "arrow-right", size: .compact) {
                    state.openDrawer()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                    .strokeBorder(Theme.blue, lineWidth: Theme.borderWidth)
            )
            .shadow(color: Theme.navy.opacity(0.14), radius: 16, y: 4)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 8)
        }
        .background(
            LinearGradient(
                colors: [Theme.canvas.opacity(0), Theme.canvas.opacity(0.92), Theme.canvas],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()
        )
    }
}

private enum CashDrawerStep: Equatable {
    case sale
    case registerPrompt
    case payment
}

struct CashCounter: View {
    let settings: CashStoreSettings
    @ObservedObject var device: CashDeviceRegister
    var cartBar: CashCartBarState? = nil
    let openRegister: () -> Void
    /// A sale another screen sends here already filled in; applied once.
    var prefill: StorePrefill? = nil
    /// After a prefilled sale is charged and its receipt closed.
    var onCharged: (() -> Void)? = nil
    @EnvironmentObject private var workspace: Workspace
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0
    /// The sale beside the products only where both fit: an open iPhone Duo or an iPad on its side
    /// of the menu may be too narrow, and then the sale waits in the bar at the bottom, as on a phone.
    private var beside: Bool { sizeClass == .regular && (width == 0 || width >= 760) }

    @State private var query = ""
    @State private var type = "product"
    @State private var products: [CashProduct] = []
    @State private var loadedProductsFor: String?
    @State private var otherMatches = 0
    @State private var loadingProducts = true
    @State private var productsError: String?
    @State private var cart: [CashCartLine] = []
    @State private var client: PickedClient?
    @State private var petId: String?
    @State private var walkInName = ""
    @State private var account: CashAccount?
    @State private var billIds: Set<String> = []
    @State private var ticketDiscount: Int?
    @State private var discountUnreadable = false
    @State private var discountReason = ""
    @StateObject private var form = FormState()
    @State private var picking = false
    @State private var paying = false
    @State private var clearing = false
    @State private var pricing: CashCartLine?
    @State private var drawerOpen = false
    @State private var drawerStep: CashDrawerStep = .sale
    @State private var openingTodayRegister: CashRegister?
    @State private var closingStaleSession: CashSession?
    @State private var offerOpenAfterClose = false
    @State private var done: CashChargeDone?
    /// The receipt waits for the payment sheet to leave before it shows.
    @State private var pendingDone: CashChargeDone?
    @State private var resets = 0
    @State private var prefillApplied = false
    /// Bills sent here to charge: said so when one was paid meanwhile.
    @State private var pendingBills: [String]?
    @State private var lookingUp = false
    @State private var ambiguous: CashAmbiguousCode?
    @State private var editing: CashProduct?
    @State private var showCatalog = false
    @State private var catalogItemId: String?
    /// A prefilled sale was charged: closing its receipt goes back.
    @State private var chargedPrefill = false

    private var canOverridePrice: Bool { workspace.can(.salesOverridePrice) }
    private var canEditCatalog: Bool { workspace.can(.catalogEdit) }
    private var canDiscount: Bool { workspace.can(.billingApplyDiscount) }
    private var canCollectBills: Bool { workspace.can(.billingRecordPayment) }
    private var canDispenseControlled: Bool { workspace.can(.pharmacyDispenseControlled) }
    private var typeKey: String { "pawmiaw.store.sell-type:\(workspace.current?.clinicId ?? "")" }

    private var openBills: [CashAccount.Open] { canCollectBills ? account?.open ?? [] : [] }
    private var selectedBills: [CashAccount.Open] { openBills.filter { billIds.contains($0.id) } }
    private var billsTotal: Int { selectedBills.reduce(0) { $0 + $1.balanceDueAmount } }
    private var credit: Int { client != nil ? account?.credit ?? 0 : 0 }
    private var totals: CashSaleMath.Totals { CashSaleMath.totals(cart, ticketDiscount: ticketDiscount ?? 0, pricesIncludeTax: settings.pricesIncludeTax) }
    private var grandTotal: Int { totals.total + billsTotal }
    private var ticketNeedsReason: Bool { cashDiscountNeedsReason(min(ticketDiscount ?? 0, totals.gross), of: totals.gross) }
    private var saleReason: String? { ticketNeedsReason ? discountReason.nonEmpty : nil }
    private var needsPatient: CashCartLine? { cart.first { $0.product.needsPrescription && (client == nil || petId == nil) } }
    private var needsPrescription: CashCartLine? { needsPatient == nil ? cart.first { $0.product.needsPrescription && $0.prescriptionItemId == nil } : nil }
    private var needsVet: CashCartLine? { canDispenseControlled ? nil : cart.first { $0.product.controlSchedule != nil } }
    private var needsPrice: CashCartLine? { cart.first { $0.unit <= 0 } }
    private var blocked: Bool { (cart.isEmpty && selectedBills.isEmpty) || needsPatient != nil || needsPrescription != nil || needsVet != nil || needsPrice != nil }

    private var needsRegisterGuidance: Bool {
        cashCanRunShift(workspace) && device.register != nil && (device.sessionId == nil || device.stale)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            dailyRegisterBanner
            if beside {
                HStack(alignment: .top, spacing: 20) {
                    productsColumn.frame(maxWidth: .infinity)
                    saleColumn.frame(width: 400)
                }
            } else {
                productsColumn
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
        .onChange(of: beside, initial: true) { _, now in cartBar?.isBeside = now }
        .task(id: productsQuery) {
            try? await Task.sleep(for: .milliseconds(180))
            guard !Task.isCancelled else { return }
            await loadProducts()
        }
        .task(id: client?.id) { await loadAccount() }
        .task { await applyPrefill() }
        .onAppear {
            type = UserDefaults.standard.string(forKey: typeKey) ?? "product"
            syncCartBar()
        }
        .onDisappear {
            cartBar?.isVisible = false
        }
        .onChange(of: cart) { _, _ in
            syncCartBar()
            if cart.isEmpty && selectedBills.isEmpty && client == nil && drawerOpen && drawerStep == .sale {
                drawerOpen = false
            }
        }
        .onChange(of: billIds) { _, _ in
            syncCartBar()
            if cart.isEmpty && selectedBills.isEmpty && client == nil && drawerOpen && drawerStep == .sale {
                drawerOpen = false
            }
        }
        .onChange(of: client?.id) { _, _ in syncCartBar() }
        .onChange(of: ticketDiscount) { _, _ in syncCartBar() }
        .onChange(of: account?.open.count) { _, _ in syncCartBar() }
        .sheet(item: $ambiguous) { found in
            CashAmbiguousCodeSheet(found: found) { product in
                add(product)
                query = ""
            }
        }
        .sheet(item: $editing, onDismiss: {
            // The Catalog opens once the quick edit has left.
            if catalogItemId != nil && !showCatalog { showCatalog = true }
        }) { product in
            CashQuickEditSheet(product: product, settings: settings, onSaved: { saved in
                for index in cart.indices where cart[index].id == saved.catalogItemId {
                    cart[index].product = CashQuickEdit.apply(saved, to: cart[index].product)
                }
                if let index = products.firstIndex(where: { $0.catalogItemId == saved.catalogItemId }) {
                    products[index] = CashQuickEdit.apply(saved, to: products[index])
                }
            }, onOpenCatalog: { catalogItemId = product.catalogItemId })
        }
        .navigationDestination(isPresented: Binding(get: { showCatalog }, set: { showCatalog = $0; if !$0 { catalogItemId = nil } })) { CatalogScreen(openItemId: catalogItemId) }
        .sheet(item: $openingTodayRegister) { register in
            CashOpenShiftSheet(register: register) {
                Task { await device.load() }
            }
        }
        .sheet(item: $closingStaleSession, onDismiss: {
            guard offerOpenAfterClose else { return }
            offerOpenAfterClose = false
            Task {
                await device.load()
                if let register = device.register, !device.stale, device.sessionId == nil {
                    openingTodayRegister = register
                }
            }
        }) { session in
            CashCloseShiftSheet(session: session) {
                offerOpenAfterClose = true
            }
        }
        .sheet(isPresented: $drawerOpen, onDismiss: {
            drawerStep = .sale
            syncCartBar()
            if let pending = pendingDone { pendingDone = nil; done = pending }
        }) {
            phoneSaleDrawer
        }
        .sheet(isPresented: Binding(get: { !drawerOpen && picking }, set: { if !$0 { picking = false } })) {
            whoIsBuyingSheet
        }
        .sheet(isPresented: $paying, onDismiss: {
            if let pending = pendingDone { pendingDone = nil; done = pending }
        }) {
            CashCounterPaySheet(
                total: grandTotal,
                credit: credit,
                client: client,
                petId: petId,
                device: device,
                currency: settings.currency,
                automaticReceipts: settings.emailReceipts != false,
                startsWithRegisterPrompt: needsRegisterGuidance
            ) { payments, delivery in
                try await charge(payments: payments, delivery: delivery)
            }
        }
        .sheet(item: Binding(get: { drawerOpen ? nil : pricing }, set: { pricing = $0 })) { line in
            linePriceSheet(line)
        }
        .sheet(item: $done, onDismiss: {
            // A sale another screen sent here: once charged and its receipt closed, back to that screen.
            if chargedPrefill { chargedPrefill = false; onCharged?() }
        }) { result in CashChargeDoneSheet(done: result, settings: settings) }
        .sheet(isPresented: Binding(get: { !drawerOpen && clearing }, set: { if !$0 { clearing = false } })) {
            clearConfirmSheet
        }
    }

    // MARK: Daily register banner & sub-sheets

    @ViewBuilder
    private var dailyRegisterBanner: some View {
        if device.loaded, cashCanRunShift(workspace), let register = device.register {
            if device.stale, let session = device.session {
                NoticeCard(
                    tone: .warning,
                    title: LF("%@ is still open from an earlier day", register.name),
                    message: LF("Opened %@ by %@. Close it before charging today so yesterday’s count and today’s sales stay separate.", CashDay.when(session.openedAt, zone: session.zone), session.openedByName ?? "—"),
                    icon: "triangle-alert",
                    look: .banner,
                    actionTitle: L("Close previous register"),
                    action: { closingStaleSession = session }
                )
            } else if device.sessionId == nil {
                NoticeCard(
                    tone: .info,
                    title: LF("Start the day: open %@", register.name),
                    message: L("Open today’s register before charging so cash, card and transfer sales all land in today’s close."),
                    icon: "lock-open",
                    look: .banner,
                    actionTitle: L("Open today’s register"),
                    action: { openingTodayRegister = register }
                )
            }
        }
    }

    private var whoIsBuyingSheet: some View {
        CashWhoIsBuyingSheet(client: client, petId: petId) { chosen, pet in
            if chosen.id != client?.id { billIds = [] }
            client = chosen
            petId = pet
        }
    }

    private func linePriceSheet(_ line: CashCartLine) -> some View {
        CashLinePriceSheet(line: line) { price in
            if let index = cart.firstIndex(where: { $0.id == line.id }) {
                cart[index].unitAmount = price == cart[index].product.unitAmount ? nil : price
            }
        }
    }

    private var clearConfirmSheet: some View {
        ConfirmSheet(
            title: L("Clear this sale?"),
            message: L("Everything in it comes off, and it goes back to a walk-in customer. Nothing has been charged."),
            confirmTitle: L("Clear the sale"),
            destructive: true,
            cancelTitle: L("Keep it")
        ) { _ in
            reset()
            drawerOpen = false
        }
    }

    private func syncCartBar() {
        guard let cartBar else { return }
        let units = cart.reduce(0) { $0 + $1.quantity }
        let bills = selectedBills.count
        let visible = (units > 0 || bills > 0 || client != nil) && !drawerOpen
        cartBar.itemCount = units > 0 ? units : (bills > 0 ? bills : openBills.count)
        if units > 0 && bills > 0 {
            cartBar.countLabel = LP(units, "%d item", "%d items") + " + " + LP(bills, "%d bill", "%d bills")
        } else if units > 0 {
            cartBar.countLabel = LP(units, "%d item", "%d items")
        } else if bills > 0 {
            cartBar.countLabel = LP(bills, "%d bill", "%d bills")
        } else if client != nil {
            cartBar.countLabel = openBills.isEmpty ? L("Client") : LP(openBills.count, "%d open bill", "%d open bills")
        } else {
            cartBar.countLabel = ""
        }
        let names = cart.map(\.product.name)
        if !names.isEmpty {
            cartBar.itemsPreview = names.prefix(2).joined(separator: ", ") + (names.count > 2 ? "…" : "")
        } else {
            cartBar.itemsPreview = client?.ownerName ?? ""
        }
        cartBar.totalText = cashMoney(grandTotal, settings.currency)
        cartBar.openDrawer = {
            drawerStep = .sale
            drawerOpen = true
        }
        cartBar.isVisible = visible
    }

    // MARK: Products

    private var productsQuery: String { "\(type)|\(query)" }

    /// The search (a scanner types here and presses Return; the scan mark opens the camera),
    /// what the list shows, and the cards (web: store-product-grid.tsx).
    @ViewBuilder private var productsColumn: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 8) {
                BarcodeSearchField(prompt: L("Search or scan a product"), text: $query,
                                   onSubmit: { Task { await handleScan(nil, format: nil) } },
                                   onScan: { scan in Task { await handleScan(scan.code, format: scan.format) } })
                Segmented(options: [
                    .init("product", L("Products"), icon: "package", tone: .hue(.peach)),
                    .init("service", L("Services"), icon: "briefcase-medical", tone: .hue(.sky)),
                    .init("all", L("All@kind"), icon: "layout-grid", tone: .page),
                ], selection: Binding(get: { type }, set: { type = $0; UserDefaults.standard.set($0, forKey: typeKey) }), look: .raised, label: L("What to list"))
                if !beside {
                    HStack(spacing: 8) {
                        PMButton(
                            client?.ownerName.nonEmpty ?? L("Choose client or collect bills"),
                            systemImage: client != nil ? "user-check" : "user-round",
                            variant: .outline,
                            size: .compact
                        ) {
                            if client != nil {
                                drawerStep = .sale
                                drawerOpen = true
                            } else {
                                picking = true
                            }
                        }
                        if client != nil && !openBills.isEmpty {
                            Chip(text: LP(openBills.count, "%d open bill", "%d open bills"), tone: .warn, icon: "receipt-text")
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            if loadedProductsFor != productsQuery || (loadingProducts && products.isEmpty) {
                LoadingState()
            } else if let productsError, products.isEmpty {
                ErrorState(message: productsError) { await loadProducts() }
            } else if products.isEmpty {
                emptyProducts
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 256), spacing: 10, alignment: .top)], spacing: 10) {
                    ForEach(products) { product in
                        CashProductCard(product: product, inCart: cart.first { $0.id == product.id }?.quantity ?? 0, canEdit: canEditCatalog,
                                        onAdd: { add(product) }, onEdit: { editing = product })
                    }
                }
            }
        }
    }

    @ViewBuilder private var emptyProducts: some View {
        let other: String? = type == "product" ? "service" : type == "service" ? "product" : nil
        let switchTitle: String? = other.flatMap { other in
            guard otherMatches > 0 else { return nil }
            if query.nonEmpty != nil {
                return other == "service" ? LP(otherMatches, "%d service matches", "%d services match") : LP(otherMatches, "%d product matches", "%d products match")
            }
            return other == "service" ? L("See services") : L("See products")
        }
        if let q = query.nonEmpty {
            EmptyState(systemImage: "search",
                       title: type == "product" ? LF("No product matches “%@”", q) : type == "service" ? LF("No service matches “%@”", q) : LF("Nothing matches “%@”", q),
                       message: switchTitle != nil ? (other == "service" ? L("It is listed under Services.") : L("It is listed under Products.")) : L("Check the spelling, or scan the barcode."),
                       actionTitle: switchTitle, action: switchTitle != nil ? { if let other { type = other } } : nil,
                       accent: Theme.mango, panel: true)
        } else {
            let manages = workspace.canAny(.catalogCreate, .catalogEdit)
            EmptyState(systemImage: type == "service" ? "briefcase-medical" : "package",
                       title: type == "product" ? L("No products to sell yet") : type == "service" ? L("No services to sell yet") : L("Your catalog is empty"),
                       message: manages
                           ? (type == "product" ? L("Add what you sell at the counter — food, medicine, accessories — in the Catalog, and it shows up here.") : L("Add products and services in the Catalog to sell them here."))
                           : L("Whoever manages the Catalog adds what is sold here."),
                       actionTitle: manages ? (type == "service" ? L("Add services in the Catalog") : L("Add products in the Catalog")) : switchTitle,
                       action: manages ? { showCatalog = true } : (switchTitle != nil ? { if let other { type = other } } : nil),
                       accent: Theme.mango, panel: true)
        }
    }

    // MARK: The sale

    /// The sale (web: the counter's aside): who buys, what they already owe,
    /// the cart, then the totals and Charge on a pale blue band.
    @ViewBuilder private var saleColumn: some View {
        FormScroll(form: form) {
            VStack(alignment: .leading, spacing: 0) {
                customerSection
                    .padding(16)
                if !openBills.isEmpty {
                    RowDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        eyebrow(L("Also owes"))
                        ForEach(openBills) { bill in billRow(bill) }
                    }
                    .padding(16)
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 0) {
                    if cart.isEmpty {
                        EmptyState(systemImage: "shopping-cart", title: selectedBills.isEmpty ? L("Tap a product to add it.") : L("Anything else from the counter? Tap a product."), accent: Theme.mango)
                            .padding(16)
                    } else {
                        ForEach(Array(cart.enumerated()), id: \.element.id) { index, line in
                            if index > 0 { RowDivider() }
                            cartRow(index: index, line: line)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 12)
                        }
                    }
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 8) { totalsSection }
                    .padding(16)
                    .background(Theme.wash(Theme.aqua, 10), in: Rectangle())
            }
            .cardSurface()
        }
    }

    private func eyebrow(_ text: String) -> some View {
        Text(text.uppercased()).font(.brandText(10.9, weight: .heavy)).tracking(1.5).foregroundStyle(Theme.inkSoft)
    }

    /// Who is buying (web `StoreCustomer`): a walk-in with an optional name, or a client and which pet.
    @ViewBuilder private var customerSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(client != nil ? AnyShapeStyle(Theme.wash(Theme.mango, 35)) : AnyShapeStyle(Theme.surfaceMuted))
                    if let photo = client?.photoUrl, APIConfig.assetURL(photo) != nil {
                        Avatar(name: client?.ownerName, imageURL: photo, size: 40)
                    } else {
                        Glyph("user-round", size: 20).foregroundStyle(Theme.inkStrong)
                    }
                }
                .frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    eyebrow(L("Customer"))
                    Text(client?.ownerName ?? L("Walk-in customer")).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
                }
                Spacer(minLength: 4)
                if workspace.can(.clientsView) {
                    if client == nil {
                        PMButton(L("Choose client"), systemImage: "user-round-search", variant: .outline) { picking = true }
                    } else {
                        IconCircleButton(systemImage: "user-round-search", label: L("Change client"), tint: Theme.blue) { picking = true }
                    }
                }
                if client != nil {
                    IconCircleButton(systemImage: "x", label: L("Back to walk-in")) { client = nil; petId = nil; billIds = [] }
                }
            }
            if let client {
                let pets = client.activePets
                if !pets.isEmpty {
                    FlowLayout(spacing: 8) {
                        ForEach(pets) { pet in petPill(pet) }
                    }
                }
                HStack(alignment: .center, spacing: 8) {
                    if client.householdId != nil {
                        TagChip(text: L("Family linked"), icon: "link-2", linked: true)
                        Text(L("Uses PawMiaw: the receipt goes to their app, and medicines to the pet’s cabinet.")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                    } else {
                        TagChip(text: L("Clinic-only"), icon: "building-2")
                    }
                }
            } else {
                PMTextField(L("Name on the receipt"), text: $walkInName, optional: true, icon: "user-round")
            }
        }
    }

    private func petPill(_ pet: PickedPet) -> some View {
        let on = petId == pet.id
        return Button { petId = on ? nil : pet.id } label: {
            HStack(spacing: 8) {
                PetAvatar(name: pet.name, species: pet.petSpecies, photoURL: pet.photoUrl, size: 32)
                Text(pet.name).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
                if on { Glyph("check", size: 16).foregroundStyle(Theme.blue) }
            }
            .padding(.leading, 6)
            .padding(.trailing, 14)
            .padding(.vertical, 4)
            .frame(minHeight: 44)
            .background(on ? AnyShapeStyle(Theme.wash(Theme.aqua, 22)) : AnyShapeStyle(Color.clear), in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// What the client already owes — visits, stays, fees — picked to pay now (web `OpenBills`).
    private func billRow(_ bill: CashAccount.Open) -> some View {
        let on = billIds.contains(bill.id)
        return Button {
            if on { billIds.remove(bill.id) } else { billIds.insert(bill.id) }
        } label: {
            HStack(spacing: 12) {
                Glyph(on ? "square-check" : "square", size: 20).foregroundStyle(on ? Theme.blue : Theme.borderSoft)
                VStack(alignment: .leading, spacing: 2) {
                    Text([CashBills.sourceTitle(bill.source), bill.petName].compactMap { $0?.nonEmpty }.joined(separator: " · ")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1)
                    Text([bill.folio, bill.daysOverdue > 0 ? CashText.daysLate(bill.daysOverdue) : nil, bill.amountPaid > 0 ? LF("%@ paid", cashMoney(bill.amountPaid, settings.currency)) : nil].compactMap { $0 }.joined(separator: " · "))
                        .font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                }
                Spacer(minLength: 8)
                Text(cashMoney(bill.balanceDueAmount, settings.currency)).font(.brandHeading(16)).monospacedDigit().foregroundStyle(Theme.inkStrong)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .background(on ? AnyShapeStyle(Theme.wash(Theme.blue, 8)) : AnyShapeStyle(Theme.surface), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(on ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    /// A line of the sale (web `CartRow`): the name and its total, the prescription it is
    /// sold against, how many, the price each (typed for this sale when allowed), its why.
    @ViewBuilder private func cartRow(index: Int, line: CashCartLine) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 8) {
                Text(line.product.name).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Text(cashMoney(totals.lines[safe: index] ?? 0, settings.currency)).font(.brandHeading(16)).monospacedDigit().foregroundStyle(Theme.inkStrong)
            }
            if !canDispenseControlled && line.product.controlSchedule != nil {
                Text(L("Controlled: a vet hands it over.")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.destructive)
            }
            if (line.product.needsPrescription || line.prescriptionItemId != nil) && petId != nil {
                CashPrescriptionPicker(petId: petId, catalogItemId: line.product.catalogItemId, selection: Binding(get: { cart[safe: index]?.prescriptionItemId }, set: { value in if cart.indices.contains(index) { cart[index].prescriptionItemId = value } }), quantity: line.quantity)
            }
            HStack(spacing: 8) {
                CashQuantityStepper(quantity: line.quantity, lessIcon: line.quantity == 1 ? "trash-2" : "minus",
                                    lessLabel: line.quantity == 1 ? LF("Remove %@", line.product.name) : L("One less"),
                                    less: { setQuantity(index, line.quantity - 1) }, more: { setQuantity(index, line.quantity + 1) })
                Spacer(minLength: 8)
                Button { if canOverridePrice { pricing = line } } label: {
                    HStack(spacing: 4) {
                        if line.unit > 0 {
                            Text(LF("%@ each", cashMoney(line.unit, settings.currency)))
                                .underline(canOverridePrice, pattern: .dot)
                        } else {
                            Chip.missing(L("No price"))
                        }
                        if line.unitAmount != nil && line.unitAmount != line.product.unitAmount {
                            Text(cashMoney(line.product.unitAmount, settings.currency)).strikethrough().foregroundStyle(Theme.inkSoft)
                        }
                    }
                    .font(Theme.text(12, weight: .semibold))
                    .foregroundStyle(canOverridePrice ? Theme.blue : Theme.inkSoft)
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .disabled(!canOverridePrice)
                .accessibilityHint(canOverridePrice ? L("Change the price for this sale") : "")
            }
            if line.lowered {
                CashReasonField(kind: .priceLowered, text: Binding(get: { cart[safe: index]?.reason ?? "" }, set: { value in if cart.indices.contains(index) { cart[index].reason = value } }), key: "line-\(line.id)", form: form)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Phone checkout drawer (Sale -> Daily register check -> Payment)

    private var phoneSaleDrawer: some View {
        CashPhoneSaleDrawer(
            step: $drawerStep,
            settings: settings,
            device: device,
            form: form,
            cartCount: cart.reduce(0) { $0 + $1.quantity },
            billCount: selectedBills.count,
            grandTotal: grandTotal,
            credit: credit,
            client: client,
            petId: petId,
            blocked: blocked,
            needsRegisterGuidance: needsRegisterGuidance,
            onClear: {
                if cart.count > 1 || !selectedBills.isEmpty { clearing = true }
                else { reset(); drawerOpen = false }
            },
            onValidateSale: {
                if discountUnreadable {
                    return form.check([("discount-amount", Money.unreadableMessage)])
                }
                return checkReasons()
            },
            onSubmitPayment: { payments, delivery in
                try await charge(payments: payments, delivery: delivery)
                drawerOpen = false
            }
        ) {
            VStack(alignment: .leading, spacing: 16) {
                customerSection
                if !openBills.isEmpty {
                    RowDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        eyebrow(L("Also owes"))
                        ForEach(openBills) { bill in billRow(bill) }
                    }
                }
                if !cart.isEmpty {
                    RowDivider()
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(cart.enumerated()), id: \.element.id) { index, line in
                            if index > 0 { RowDivider().padding(.vertical, 8) }
                            cartRow(index: index, line: line)
                        }
                    }
                }
                RowDivider()
                VStack(alignment: .leading, spacing: 8) {
                    drawerTotalsFields
                }
            }
        }
        .sheet(isPresented: $picking) { whoIsBuyingSheet }
        .sheet(item: $pricing) { line in linePriceSheet(line) }
        .sheet(isPresented: $clearing) { clearConfirmSheet }
    }

    @ViewBuilder
    private var drawerTotalsFields: some View {
        let currency = settings.currency
        if canDiscount && !cart.isEmpty {
            MoneyField(label: L("Discount"), cents: $ticketDiscount, key: "discount-amount", form: form, optional: true)
                .onPreferenceChange(UnreadableAmounts.self) { discountUnreadable = $0 }
                .id("drawer-discount-\(resets)")
        }
        if ticketNeedsReason {
            CashReasonField(kind: .discount, text: $discountReason, key: "discount", form: form)
        }
        if !selectedBills.isEmpty && !cart.isEmpty {
            totalRow(L("Bills"), cashMoney(billsTotal, currency))
            totalRow(L("Counter"), cashMoney(totals.total, currency))
        }
        if totals.discount > 0 { totalRow(L("Discounts"), "−\(cashMoney(totals.discount, currency))") }
        if totals.tax > 0 {
            let rates = Array(Set(cart.map(\.product.rate).filter { $0 > 0 })).sorted().map(cashRate).joined(separator: ", ")
            totalRow(settings.pricesIncludeTax ? LF("Tax included (%@)", rates) : LF("Tax (%@)", rates), cashMoney(totals.tax, currency))
        }
        HStack(alignment: .lastTextBaseline) {
            Text(L("Total").uppercased()).font(Theme.text(14, weight: .bold)).tracking(1.7).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 8)
            Text(cashMoney(grandTotal, currency)).font(.brandHeading(30, relativeTo: .title)).monospacedDigit().foregroundStyle(Theme.inkStrong).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.top, 4)
        if credit > 0 {
            HStack(spacing: 8) {
                Glyph("piggy-bank", size: 16).foregroundStyle(Theme.blue)
                Text(LF("%@ of credit on account.", cashMoney(credit, currency)))
            }
            .font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
        }
        if let line = needsPatient { NoticeCard(tone: .problem, title: LF("%@ needs a prescription — choose the client and the pet.", line.product.name)) }
        if let line = needsPrescription { NoticeCard(tone: .problem, title: LF("Choose the prescription for %@.", line.product.name)) }
        if let line = needsVet { NoticeCard(tone: .warning, title: LF("%@ is a controlled medicine: ask a vet to hand it over.", line.product.name)) }
        if let line = needsPrice { NoticeCard(tone: .problem, title: LF("%@ has no price: type one before charging.", line.product.name)) }
    }

    @ViewBuilder private var totalsSection: some View {
        let currency = settings.currency
        if canDiscount && !cart.isEmpty {
            MoneyField(label: L("Discount"), cents: $ticketDiscount, key: "discount-amount", form: form, optional: true)
                // On a page, not in a sheet: charging checks it.
                .onPreferenceChange(UnreadableAmounts.self) { discountUnreadable = $0 }
                .id("discount-\(resets)")
        }
        if ticketNeedsReason {
            CashReasonField(kind: .discount, text: $discountReason, key: "discount", form: form)
        }
        if !selectedBills.isEmpty && !cart.isEmpty {
            totalRow(L("Bills"), cashMoney(billsTotal, currency))
            totalRow(L("Counter"), cashMoney(totals.total, currency))
        }
        if totals.discount > 0 { totalRow(L("Discounts"), "−\(cashMoney(totals.discount, currency))") }
        if totals.tax > 0 {
            let rates = Array(Set(cart.map(\.product.rate).filter { $0 > 0 })).sorted().map(cashRate).joined(separator: ", ")
            totalRow(settings.pricesIncludeTax ? LF("Tax included (%@)", rates) : LF("Tax (%@)", rates), cashMoney(totals.tax, currency))
        }
        HStack(alignment: .lastTextBaseline) {
            Text(L("Total").uppercased()).font(Theme.text(14, weight: .bold)).tracking(1.7).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 8)
            Text(cashMoney(grandTotal, currency)).font(.brandHeading(30, relativeTo: .title)).monospacedDigit().foregroundStyle(Theme.inkStrong).lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(.top, 4)
        if credit > 0 {
            HStack(spacing: 8) {
                Glyph("piggy-bank", size: 16).foregroundStyle(Theme.blue)
                Text(LF("%@ of credit on account.", cashMoney(credit, currency)))
            }
            .font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
        }
        if let line = needsPatient { NoticeCard(tone: .problem, title: LF("%@ needs a prescription — choose the client and the pet.", line.product.name)) }
        if let line = needsPrescription { NoticeCard(tone: .problem, title: LF("Choose the prescription for %@.", line.product.name)) }
        if let line = needsVet { NoticeCard(tone: .warning, title: LF("%@ is a controlled medicine: ask a vet to hand it over.", line.product.name)) }
        if let line = needsPrice { NoticeCard(tone: .problem, title: LF("%@ has no price: type one before charging.", line.product.name)) }
        if device.sessionId == nil && !cashCanRunShift(workspace) {
            HStack(spacing: 8) {
                Glyph("lock", size: 16)
                Text(L("The register is closed: you can take card or transfer, not cash.")).frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(Theme.text(12, weight: .semibold))
            .foregroundStyle(Theme.inkSoft)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        }
        HStack(spacing: 8) {
            if !cart.isEmpty || !selectedBills.isEmpty {
                // One line goes at once; more than that asks first.
                IconCircleButton(systemImage: "trash-2", label: L("Clear the sale"), tint: Theme.blue) {
                    if cart.count > 1 || !selectedBills.isEmpty { clearing = true } else { reset() }
                }
            }
            PMButton(LF("Charge %@", cashMoney(grandTotal, currency)), systemImage: "banknote", fullWidth: true) {
                if discountUnreadable {
                    _ = form.check([("discount-amount", Money.unreadableMessage)])
                } else if checkReasons() {
                    paying = true
                }
            }
            .disabled(blocked)
        }
        .padding(.top, 4)
    }

    private func totalRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
            Spacer(minLength: 8)
            Text(value).fontWeight(.semibold).monospacedDigit()
        }
        .font(Theme.text(14))
        .foregroundStyle(Theme.inkSoft)
    }

    // MARK: Actions

    private func loadProducts() async {
        let lookup = productsQuery
        let term = query.nonEmpty
        loadingProducts = true
        defer { if lookup == productsQuery && !Task.isCancelled { loadingProducts = false } }
        let listed = type == "all" ? nil : type
        do {
            let found: [CashProduct] = try await API.get("/provider-store/products", query: ["q": term, "type": listed])
            guard lookup == productsQuery, !Task.isCancelled else { return }
            loadedProductsFor = lookup
            products = listed.map { kind in found.filter { $0.itemType == kind } } ?? found
            productsError = nil
            #if DEBUG
            if cart.isEmpty, let previewState = ProcessInfo.processInfo.environment["PAWMIAW_DEBUG_STORE_STATE"], let first = products.first(where: { $0.unitAmount > 0 && ($0.stock?.available ?? 1) > 0 }) {
                add(first)
                if previewState == "drawer" {
                    drawerStep = .sale
                    drawerOpen = true
                } else if previewState == "register" {
                    drawerStep = .registerPrompt
                    drawerOpen = true
                }
            }
            #endif
            // Fresh catalog figures for what is already in the sale (a price typed stays as typed).
            for (index, line) in cart.enumerated() {
                if let latest = found.first(where: { $0.catalogItemId == line.id }) { cart[index].product = latest }
            }
            otherMatches = 0
            if products.isEmpty, let listed, let term {
                let other = listed == "product" ? "service" : "product"
                let more: [CashProduct]? = try? await API.get("/provider-store/products", query: ["q": term, "type": other])
                guard lookup == productsQuery, !Task.isCancelled else { return }
                otherMatches = more?.filter { $0.itemType == other }.count ?? 0
            }
        } catch is CancellationError {
        } catch {
            guard lookup == productsQuery, !Task.isCancelled else { return }
            // The same search keeps the products it had.
            if loadedProductsFor != lookup {
                products = []
                otherMatches = 0
            }
            loadedProductsFor = lookup
            productsError = errorText(error)
        }
    }

    private func loadAccount() async {
        guard let client, workspace.moneyLevel >= .charging else { account = nil; return }
        account = try? await API.get("/provider-finance/clients/\(client.id)/account")
        // Say so when a bill sent here was paid meanwhile.
        if let pending = pendingBills, let account {
            let gone = pending.filter { id in !account.open.contains { $0.id == id } }
            if !gone.isEmpty { Toast.show(gone.count == 1 ? L("That bill is already paid or closed.") : L("Some of those bills are already paid or closed.")) }
            pendingBills = nil
        }
    }

    /// A code scanned (the camera hands it over) or typed and Return: looked up in every
    /// type, with its other spellings; two products with it ask which; typed by hand,
    /// Return adds the only match of the type listed.
    private func handleScan(_ scanned: String?, format: String?) async {
        guard let code = (scanned ?? query).nonEmpty, !lookingUp else { return }
        lookingUp = true
        defer { lookingUp = false }
        if scanned != nil { query = code }
        let search: (String) async throws -> [CashProduct] = { text in try await API.get("/provider-store/products", query: ["q": text]) }
        guard let found = try? await Barcode.findByCode(code, format: format, barcode: { $0.barcode }, sku: { $0.sku }, key: { $0.catalogItemId }, search: search) else { return }
        if found.matches.count > 1 {
            ambiguous = CashAmbiguousCode(code: code, products: found.matches)
            return
        }
        let listed = type == "all" ? found.found : found.found.filter { $0.itemType == type }
        if let match = found.exact ?? (listed.count == 1 ? listed[0] : nil) {
            add(match)
            query = ""
        }
    }

    // MARK: A sale sent here filled in

    /// The client and pet chosen, a hand-over's medicines against their prescription
    /// lines, the bills sent to charge selected — once. The sale is still what moves
    /// stock, money and the log.
    private func applyPrefill() async {
        guard let prefill, !prefillApplied else { return }
        prefillApplied = true
        var clientId = prefill.clientId
        var petWanted = prefill.petId
        var lines = prefill.lines
        if lines.isEmpty, let rx = prefill.prescriptionId, let handOver = try? await CashHandOver.load(rx) {
            lines = handOver.lines
            clientId = clientId ?? handOver.clientId
            petWanted = petWanted ?? handOver.petId
        }
        if let clientId {
            guard let loaded: PickedClient = try? await API.get("/provider-clients/\(clientId)") else {
                Toast.error(L("That client could not be found."))
                return
            }
            let pets = loaded.activePets
            client = loaded
            if let petWanted, pets.contains(where: { $0.id == petWanted }) {
                petId = petWanted
            } else if pets.count == 1 {
                petId = pets[0].id
            }
        }
        if !lines.isEmpty {
            await addLines(lines)
        } else {
            var bills = prefill.invoiceId.map { [$0] } ?? []
            if bills.isEmpty, let visit = prefill.appointmentId {
                let page: Page<CashInvoice>? = try? await API.get("/provider-invoices", query: ["providerAppointmentId": visit, "limit": "20", "offset": "0"])
                bills = (page?.items ?? []).filter { CashBillRules.isCollectible($0) && CashBillRules.kind($0) != "deposit" }.map(\.id)
            }
            if !bills.isEmpty {
                billIds = Set(bills)
                pendingBills = bills
                if account != nil { await loadAccount() }
            }
        }
        syncCartBar()
        if !beside && (!cart.isEmpty || !billIds.isEmpty || client != nil) {
            drawerStep = .sale
            drawerOpen = true
        }
    }

    /// Each medicine of a hand-over in the sale, against its prescription line, as much as the shelf holds.
    private func addLines(_ lines: [StorePrefill.Line]) async {
        let ids = Array(Set(lines.map(\.catalogItemId)))
        guard let found: [CashProduct] = try? await API.get("/provider-store/products", query: ["ids": ids.joined(separator: ",")]) else {
            Toast.error(L("The medicines of that prescription could not be loaded. Add them from the list."))
            return
        }
        var next: [CashCartLine] = []
        var takenByProduct: [String: Int] = [:]
        for line in lines {
            guard let product = found.first(where: { $0.catalogItemId == line.catalogItemId }) else {
                Toast.error(L("A medicine of that prescription is no longer sold here."))
                continue
            }
            var quantity = max(1, Int(line.quantity.rounded(.up)))
            if let available = product.stock?.available, product.stock?.allowBackorder != true {
                let remaining = available - (takenByProduct[product.catalogItemId] ?? 0)
                if remaining <= 0 {
                    Toast.error(Self.outOfStock(product))
                    continue
                }
                if quantity > remaining {
                    Toast.show(Self.onlyLeft(remaining, product.name))
                    quantity = remaining
                }
            }
            takenByProduct[product.catalogItemId, default: 0] += quantity
            if let index = next.firstIndex(where: { $0.id == product.catalogItemId && $0.prescriptionItemId == line.prescriptionItemId }) {
                next[index].quantity += quantity
            } else {
                next.append(CashCartLine(product: product, quantity: quantity, unitAmount: nil, prescriptionItemId: line.prescriptionItemId))
            }
        }
        billIds = []
        cart = next
    }

    private func add(_ product: CashProduct) {
        if product.unitAmount <= 0 && !canOverridePrice {
            Toast.error(LF("%@ has no price — put one in the Catalog before selling it.", product.name))
            return
        }
        let inCart = cart.first { $0.id == product.id }?.quantity ?? 0
        if let available = product.stock?.available, product.stock?.allowBackorder != true, inCart + 1 > available {
            Toast.error(available <= 0 ? Self.outOfStock(product) : Self.onlyLeft(available, product.name))
            return
        }
        if let index = cart.firstIndex(where: { $0.id == product.id }) {
            cart[index].quantity += 1
        } else {
            cart.append(CashCartLine(product: product, quantity: 1, unitAmount: nil))
            if product.unitAmount <= 0 { pricing = cart.last }
        }
    }

    private func setQuantity(_ index: Int, _ quantity: Int) {
        guard cart.indices.contains(index) else { return }
        if quantity <= 0 { cart.remove(at: index); return }
        let line = cart[index]
        if let available = line.product.stock?.available, line.product.stock?.allowBackorder != true, quantity > available {
            Toast.error(Self.onlyLeft(available, line.product.name))
            return
        }
        cart[index].quantity = quantity
    }

    static func outOfStock(_ product: CashProduct) -> String {
        (product.stock?.expiredUnits ?? 0) > 0 ? LF("%@: what is on the shelf has expired", product.name) : LF("%@ is out of stock", product.name)
    }

    static func onlyLeft(_ count: Int, _ name: String) -> String {
        count == 1 ? LF("Only 1 left of %@", name) : LF("Only %d left of %@", count, name)
    }

    /// Every missing reason marked, the first scrolled to (docs/money-access-levels.md).
    private func checkReasons() -> Bool {
        var rules: [(String, String?)] = []
        for line in cart where line.lowered {
            rules.append(("line-\(line.id)", line.reason.nonEmpty == nil && saleReason == nil ? CashReasonKind.priceLowered.required : nil))
        }
        rules.append(("discount", ticketNeedsReason && saleReason == nil ? CashReasonKind.discount.required : nil))
        return form.check(rules)
    }

    private func reset() {
        cart = []
        client = nil
        petId = nil
        billIds = []
        walkInName = ""
        ticketDiscount = nil
        discountReason = ""
        form.errors = [:]
        query = ""
        resets += 1
    }

    /// The charge last sent and its request id: sent again unchanged, it keeps the id so it is never charged twice.
    @State private var lastCharge: (key: String, id: String)?

    private func charge(payments: [[String: Any?]], delivery: [String: Any?]) async throws {
        let lines: [[String: Any?]] = cart.map { line in
            var entry: [String: Any?] = ["catalogItemId": line.product.catalogItemId, "quantity": line.quantity, "unitAmount": line.unitAmount]
            if let rx = line.prescriptionItemId { entry["prescriptionItemId"] = rx }
            if line.lowered, let reason = line.reason.nonEmpty { entry["adjustmentReason"] = reason }
            return entry
        }
        let activeSessionId = device.stale ? nil : device.sessionId
        let clampedDiscount = min(ticketDiscount ?? 0, totals.gross)
        let key = "\(client?.id ?? "")|\(petId ?? "")|\(walkInName)|\(selectedBills.map(\.id))|\(cart.map { "\($0.id):\($0.quantity):\($0.unit)" })|\(clampedDiscount)|\(payments.count)|\(activeSessionId ?? "")"
        let requestId = lastCharge?.key == key ? lastCharge!.id : cashRequestId()
        lastCharge = (key, requestId)
        let stockMoved = cart.contains { $0.product.stock != nil }
        let usesCredit = payments.contains { ($0["method"] as? String) == "credit" }
        do {
            if let client, !selectedBills.isEmpty || usesCredit {
                var body: [String: Any?] = [
                    "clientRequestId": requestId,
                    "providerClientId": client.id,
                    "providerClientPetId": petId,
                    "invoiceIds": selectedBills.map(\.id),
                    "lines": lines,
                    "ticketDiscount": clampedDiscount > 0 ? clampedDiscount : nil,
                    "discountReason": saleReason,
                    "payments": payments,
                    "registerSessionId": activeSessionId,
                    "note": nil,
                ]
                body.merge(delivery) { _, new in new }
                // Where it is sold when no register is open; an open register decides instead.
                if let locationId = Workspace.shared.locationId { body["locationId"] = locationId }
                let result: CashCheckoutResult = try await API.post("/provider-store/checkout", body: body)
                var sale: CashSale?
                if let saleId = result.saleId { sale = try? await API.get("/provider-store/sales/\(saleId)") }
                pendingDone = CashChargeDone(sale: sale, checkout: result, stockMoved: stockMoved, emailedTo: result.receipt?.emailedTo, clientEmail: client.ownerEmail)
            } else {
                var body: [String: Any?] = [
                    "clientRequestId": requestId,
                    "registerSessionId": activeSessionId,
                    "providerClientId": client?.id,
                    "providerClientPetId": petId,
                    "customerName": client == nil ? walkInName.nonEmpty : nil,
                    "lines": lines,
                    "ticketDiscount": clampedDiscount > 0 ? clampedDiscount : nil,
                    "discountReason": saleReason,
                    "payments": payments,
                    "note": nil,
                ]
                body.merge(delivery) { _, new in new }
                // Where it is sold when no register is open; an open register decides instead.
                if let locationId = Workspace.shared.locationId { body["locationId"] = locationId }
                if client == nil { body["saveReceiptEmail"] = false }
                let sale: CashSale = try await API.post("/provider-store/sales", body: body)
                pendingDone = CashChargeDone(sale: sale, checkout: nil, stockMoved: stockMoved, emailedTo: sale.receiptEmailedTo, clientEmail: client?.ownerEmail)
            }
            lastCharge = nil
            if prefill != nil && onCharged != nil { chargedPrefill = true }
            reset()
            NotificationCenter.default.post(name: CashDeviceRegister.changed, object: nil)
            announceDataChanged()
        } catch {
            // Keep `lastCharge` on timeouts / offline / 5xx so a retry reuses `clientRequestId` and never double-charges.
            if let api = error as? APIError, api.isRefusal { lastCharge = nil }
            if cashAsksReason(error) {
                paying = false
                drawerStep = .sale
                let message = errorText(error)
                let key = ticketNeedsReason ? "discount" : (cart.first { $0.lowered }.map { "line-\($0.id)" } ?? "discount")
                _ = form.check([(key, message)])
                throw CashHandled()
            }
            // Refusals the counter can point at; the server's sentence is already in the reader's language.
            switch cashErrorCode(error) {
            case "pet_archived":
                petId = nil
                Toast.error(error, fallback: L("This pet is archived: restore it to sell for it."))
                throw CashHandled()
            case "pack_base_archived":
                Toast.error(error, fallback: L("A pack in the sale draws on a product that is archived: take it out of the sale."))
                throw CashHandled()
            case "location_not_assigned":
                Toast.error(error, fallback: L("You do not work at this register’s location."))
                throw CashHandled()
            default:
                throw error
            }
        }
    }
}

/// An error the counter already showed (under its field): the sheet stays quiet.
struct CashHandled: Error {}

extension Array {
    fileprivate subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - Shared pieces of the Store's sheets

/// − count + in a 2 pt capsule, 44 pt targets (web: the cart line's and the return's quantity).
struct CashQuantityStepper: View {
    let quantity: Int
    var lessIcon: String = "minus"
    var lessLabel: String = L("One less")
    var lessDisabled: Bool = false
    var moreDisabled: Bool = false
    let less: () -> Void
    let more: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: less) { Glyph(lessIcon, size: 16).frame(width: 44, height: 44).contentShape(Circle()) }
                .buttonStyle(.plain)
                .disabled(lessDisabled)
                .opacity(lessDisabled ? 0.4 : 1)
                .accessibilityLabel(lessLabel)
            Text("\(quantity)").font(Theme.text(14, weight: .bold)).monospacedDigit().frame(minWidth: 28)
            Button(action: more) { Glyph("plus", size: 16).frame(width: 44, height: 44).contentShape(Circle()) }
                .buttonStyle(.plain)
                .disabled(moreDisabled)
                .opacity(moreDisabled ? 0.4 : 1)
                .accessibilityLabel(L("One more"))
        }
        .foregroundStyle(Theme.inkStrong)
        .overlay(Capsule().strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L("Quantity"))
    }
}

/// Who a sheet is about, under its header (web `ModalContextPills`): the client
/// and the pet as soft 32 pt pills, and the client's link to PawMiaw.
struct CashContextPills: View {
    let client: String?
    var linked: Bool? = nil
    var pets: [String] = []

    /// The shared pills (web `ModalContextPills`).
    var body: some View { ContextPills(client: client, linked: linked, pets: pets) }
}

/// One thing to sell (web `ProductCard`): its photo or a small tinted icon, the
/// name, the price and — for products — what is left. The whole card adds it;
/// the pencil (people who edit the catalog) opens the quick edit.
struct CashProductCard: View {
    let product: CashProduct
    var inCart: Int = 0
    var canEdit: Bool = false
    let onAdd: () -> Void
    var onEdit: () -> Void = {}

    private var tone: Hue { product.isService ? .sky : .peach }
    private var icon: String {
        if product.isService { return "briefcase-medical" }
        switch product.productKind {
        case "medication": return "pill"
        case "food": return "paw-print"
        case "supply": return "boxes"
        case "accessory": return "shopping-bag"
        case "other": return "sparkles"
        default: return "package"
        }
    }

    var body: some View {
        Button(action: onAdd) {
            HStack(alignment: .center, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous).fill(Theme.wash(tone.color, 24))
                    Glyph(icon, size: 20).foregroundStyle(Theme.inkStrong)
                    if let url = APIConfig.assetURL(product.photoUrl) {
                        AsyncImage(url: url) { phase in
                            if let image = phase.image { image.resizable().scaledToFill() }
                        }
                    }
                }
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(2).multilineTextAlignment(.leading)
                    FlowLayout(spacing: 8, lineSpacing: 4) {
                        if product.unitAmount > 0 {
                            Text(cashMoney(product.unitAmount, product.currency)).font(.brandHeading(16)).monospacedDigit().foregroundStyle(Theme.inkStrong)
                        } else {
                            Chip.missing(L("No price"))
                        }
                        if stockLevel != nil {
                            stockTag
                        } else {
                            HueChip(text: product.isService ? L("Service") : L("Product"), hue: tone)
                        }
                        if product.needsPrescription { Chip(text: "Rx", tone: .warn).accessibilityLabel(L("Prescription only")) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if canEdit || !stockOut {
                    HStack(spacing: 6) {
                        // The pencil's slot: the button itself sits over it.
                        if canEdit { Color.clear.frame(width: 36, height: 36) }
                        if !stockOut {
                            Glyph("plus", size: 16)
                                .foregroundStyle(inCart > 0 ? Theme.onBlue : Theme.inkStrong)
                                .frame(width: 32, height: 32)
                                .background(inCart > 0 ? AnyShapeStyle(Theme.blue) : AnyShapeStyle(Theme.wash(Theme.blue, 14)), in: Circle())
                                .overlay(alignment: .topTrailing) {
                                    if inCart > 0 { CountBadge(count: inCart, color: Theme.inkStrong).offset(x: 8, y: -8) }
                                }
                        }
                    }
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(inCart > 0 ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(stockOut)
        .opacity(stockOut ? 0.6 : 1)
        .overlay(alignment: .bottomTrailing) {
            if canEdit {
                IconCircleButton(systemImage: "pencil", label: LF("Edit %@", product.name), action: onEdit)
                    .padding(.trailing, stockOut ? 10 : 10 + 32 + 6)
                    .padding(.bottom, 10)
            }
        }
        .contextMenu {
            if canEdit {
                Button(action: onEdit) { GlyphLabel(LF("Edit %@", product.name), icon: "pencil") }
            }
        }
    }

    private var stockOut: Bool { stockLevel == "out" && product.stock?.allowBackorder != true }

    /// Out, low or in stock — Inventory's own rule; nil when the stock is not counted.
    private var stockLevel: String? {
        guard let stock = product.stock, let available = stock.available else { return nil }
        if available <= 0 || stock.outOfStock == true { return "out" }
        if stock.lowStockAlert == false { return "in" }
        if let low = stock.lowStock, (stock.reorderPoint ?? 0) > 0 || stock.outOfStock != nil { return low ? "low" : "in" }
        return available <= 3 ? "low" : "in"
    }

    /// The stock in three tones: red out, mango low, green in stock.
    @ViewBuilder private var stockTag: some View {
        if let level = stockLevel, let available = product.stock?.available {
            switch level {
            case "out": Chip(text: product.stock?.allowBackorder == true ? L("On backorder") : (product.stock?.expiredUnits ?? 0) > 0 ? L("Expired") : L("Out of stock"), tone: .danger)
            case "low": Chip(text: LP(available, "%d left", "%d left"), tone: .warn)
            default: HueChip(text: LF("%d in stock", available), hue: .mint)
            }
        }
    }
}

// MARK: - Sheets

/// "Who is buying?": the client, and the pet when it is for one of them.
struct CashWhoIsBuyingSheet: View {
    let client: PickedClient?
    let petId: String?
    let onChoose: (PickedClient, String?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: PickedClient?
    @State private var pet: String?
    @StateObject private var form = FormState()

    var body: some View {
        ProviderModal(title: L("Who is buying?"), subtitle: L("Choose the client, and the pet when it is for one of them. A prescription needs both."), systemImage: "user-round-search", accent: .aqua, isDirty: chosen?.id != client?.id || pet != petId, form: form, primaryTitle: L("Use this client"), primaryIcon: "check") {
            guard form.check([("client", chosen == nil ? L("Choose the client first.") : nil)]), let chosen else { return }
            onChoose(chosen, pet)
            dismiss()
        } content: {
            ClientPetPicker(client: $chosen, petIds: Binding(get: { pet.map { [$0] } ?? [] }, set: { pet = $0.first }), form: form)
        }
        .onAppear { chosen = client; pet = petId }
    }
}

/// A price typed at the counter for this sale only.
struct CashLinePriceSheet: View {
    let line: CashCartLine
    let onSave: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var price: Int?
    @State private var seed = 0
    @StateObject private var form = FormState()

    var body: some View {
        ProviderModal(title: L("Type a price"), subtitle: line.product.name, systemImage: "tag", accent: .butter, isDirty: price != line.unitAmount, form: form, primaryTitle: L("OK")) {
            guard form.check([("price", (price ?? 0) <= 0 ? L("Enter an amount") : nil)]) else { return }
            onSave(price ?? 0)
            dismiss()
        } content: {
            MoneyField(label: L("Change the price for this sale"), cents: $price, key: "price", form: form,
                       hint: line.product.unitAmount > 0 ? LF("Catalog price %@", cashMoney(line.product.unitAmount)) : nil)
                .id(seed)
        }
        .presentationDetents([.medium])
        .onAppear { price = line.unit > 0 ? line.unit : nil; seed += 1 }
    }
}

/// Guided daily register prompt shared by the iPhone checkout drawer and iPad payment sheet.
private struct CashDailyRegisterStepBody: View {
    @ObservedObject var device: CashDeviceRegister
    let currency: String?
    @Binding var openingCash: Int?
    @Binding var openingNote: String
    @Binding var unreadable: Bool
    let seed: Int

    var body: some View {
        if let register = device.register {
            if device.stale, let session = device.session {
                FormNotice(
                    tone: .warn,
                    title: LF("%@ was opened on an earlier day", register.name),
                    message: LF("Opened %@ by %@. Closing it before starting today’s sales is recommended so yesterday’s cash and card totals stay separate from today’s.", CashDay.when(session.openedAt, zone: session.zone), session.openedByName ?? "—")
                )
                CashShiftFigures(session: session)
            } else {
                let suggested = register.lastCashLeft
                FormNotice(
                    tone: .info,
                    title: L("Recommended at the start of the day"),
                    message: L("When today’s register is open, every cash, card and transfer sale goes into today’s close. Count it at the end of the day to wrap up."),
                    icon: "lock-open"
                )
                MoneyField(
                    label: L("Starting cash"),
                    cents: $openingCash,
                    key: "opening-cash",
                    hint: suggested.map { LF("The last close left %@ in the drawer. Count it and change it if needed.", cashMoney($0, currency)) }
                        ?? L("Count the cash in the drawer now ($0 if empty); tonight’s close checks against it.")
                )
                .id(seed)
                .onPreferenceChange(UnreadableAmounts.self) { unreadable = $0 }

                if let suggested, let amount = openingCash, amount != suggested {
                    FormNotice(tone: .warn, message: amount < suggested
                               ? LF("%@ less than the last close left.", cashMoney(suggested - amount, currency))
                               : LF("%@ more than the last close left.", cashMoney(amount - suggested, currency)))
                    PMTextField(L("Note"), text: $openingNote, prompt: L("Why (optional): taken to the bank, change brought in…"), optional: true, icon: "notebook-pen")
                }
            }
        }
    }
}

/// Phone's unified checkout drawer: 1. Sale -> (Daily register check if needed) -> 2. Payment.
private struct CashPhoneSaleDrawer<SaleContent: View>: View {
    @Binding var step: CashDrawerStep
    let settings: CashStoreSettings
    @ObservedObject var device: CashDeviceRegister
    @ObservedObject var form: FormState
    let cartCount: Int
    let billCount: Int
    let grandTotal: Int
    let credit: Int
    let client: PickedClient?
    let petId: String?
    let blocked: Bool
    let needsRegisterGuidance: Bool
    let onClear: () -> Void
    let onValidateSale: () -> Bool
    let onSubmitPayment: ([[String: Any?]], [String: Any?]) async throws -> Void
    @ViewBuilder let saleContent: () -> SaleContent

    @Environment(\.dismiss) private var dismiss
    @StateObject private var tenders = CashTenders()
    @StateObject private var payForm = FormState()
    @State private var working = false
    @State private var email = ""
    @State private var sendReceipt = false
    @State private var openingCash: Int?
    @State private var openingNote = ""
    @State private var openingUnreadable = false
    @State private var openingSeed = 0
    @State private var closingSession: CashSession?

    private var registerOpenToday: Bool { device.sessionId != nil && !device.stale }

    private var saleSubtitle: String {
        var parts: [String] = []
        if cartCount > 0 { parts.append(LP(cartCount, "%d item", "%d items")) }
        if billCount > 0 { parts.append(LP(billCount, "%d bill", "%d bills")) }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        Group {
            switch step {
            case .sale:
                ProviderModal(
                    title: L("Current sale"),
                    subtitle: saleSubtitle,
                    systemImage: "shopping-cart",
                    accent: .aqua,
                    isDirty: false,
                    form: form,
                    primaryTitle: LF("Charge %@", cashMoney(grandTotal, settings.currency)),
                    cancelTitle: L("Add more"),
                    steps: ModalSteps(steps: [(L("Sale"), "shopping-cart"), (L("Payment"), "credit-card")], current: 0),
                    secondaryActions: [ModalAction(L("Clear@sale"), icon: "trash-2", tint: Theme.destructive, action: onClear)],
                    primaryIcon: "banknote",
                    primaryDisabled: blocked,
                    onPrimary: proceedFromSale
                ) {
                    saleContent()
                }
            case .registerPrompt:
                let isStale = device.stale && device.session != nil
                ProviderModal(
                    title: isStale ? L("Close previous register first?") : LF("Open %@ for today?", device.register?.name ?? L("Register")),
                    subtitle: isStale
                        ? L("We recommend closing the earlier day’s register before starting today’s charges.")
                        : L("Open today’s register before charging so cash, card and transfer sales land in today’s close."),
                    systemImage: isStale ? "triangle-alert" : "lock-open",
                    accent: isStale ? .mango : .aqua,
                    isDirty: false,
                    form: payForm,
                    primaryTitle: isStale
                        ? L("Close previous register")
                        : LF("Open with %@ & charge", cashMoney(openingCash ?? 0, settings.currency)),
                    isWorking: working,
                    onBack: { withAnimation(.easeOut(duration: 0.2)) { step = .sale } },
                    secondaryActions: isStale ? [] : [
                        ModalAction(L("Skip (card/transfer)"), icon: "credit-card") { startPayment() }
                    ],
                    primaryIcon: isStale ? "lock" : "lock-open",
                    onPrimary: {
                        if isStale, let session = device.session {
                            closingSession = session
                        } else if let register = device.register {
                            openRegisterAndContinue(register)
                        } else {
                            startPayment()
                        }
                    }
                ) {
                    CashDailyRegisterStepBody(
                        device: device,
                        currency: settings.currency,
                        openingCash: $openingCash,
                        openingNote: $openingNote,
                        unreadable: $openingUnreadable,
                        seed: openingSeed
                    )
                }
            case .payment:
                ProviderModal(
                    title: LF("Charge %@", cashMoney(grandTotal, settings.currency)),
                    subtitle: L("Split it across methods if the customer pays part in cash and part by card."),
                    systemImage: "credit-card",
                    accent: .aqua,
                    isDirty: false,
                    form: payForm,
                    primaryTitle: tenders.remaining > 0 && client != nil
                        ? LF("Charge %@ · %@ on account", cashMoney(tenders.paid, settings.currency), cashMoney(tenders.remaining, settings.currency))
                        : L("Complete sale"),
                    isWorking: working,
                    cancelTitle: L("Close"),
                    steps: ModalSteps(steps: [(L("Sale"), "shopping-cart"), (L("Payment"), "credit-card")], current: 1),
                    onBack: { withAnimation(.easeOut(duration: 0.2)) { step = .sale } },
                    primaryIcon: "banknote",
                    onPrimary: submitPayment
                ) {
                    if let client {
                        CashContextPills(client: client.name, linked: client.householdId != nil, pets: client.activePets.filter { $0.id == petId }.map(\.name))
                    }
                    CashTendersView(state: tenders, registerOpen: registerOpenToday)
                    CashRegisterGate(device: device, wantsCash: tenders.wantsCash)
                    CashReceiptEmailField(clientEmail: client?.ownerEmail, automatic: settings.emailReceipts != false, email: $email, send: $sendReceipt)
                }
            }
        }
        .presentationDetents([.large])
        .sheet(item: $closingSession) { session in
            CashCloseShiftSheet(session: session) {
                Task {
                    await device.load()
                    prepareOpeningDefault()
                }
            }
        }
    }

    private func prepareOpeningDefault() {
        if let register = device.register {
            openingCash = register.lastCashLeft ?? register.defaultOpeningCash ?? 0
            openingNote = ""
            openingSeed += 1
        }
    }

    private func proceedFromSale() {
        guard onValidateSale() else { return }
        if needsRegisterGuidance {
            prepareOpeningDefault()
            withAnimation(.easeOut(duration: 0.2)) { step = .registerPrompt }
        } else {
            startPayment()
        }
    }

    private func startPayment() {
        tenders.start(total: grandTotal, credit: credit, registerOpen: registerOpenToday, allowBalance: client != nil, currency: settings.currency)
        withAnimation(.easeOut(duration: 0.2)) { step = .payment }
    }

    private func openRegisterAndContinue(_ register: CashRegister) {
        if openingUnreadable {
            Toast.error(Money.unreadableMessage)
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                let _: EmptyResponse = try await API.post(
                    "/provider-store/registers/\(register.id)/open",
                    body: ["openingCash": openingCash ?? 0, "note": openingNote.nonEmpty]
                )
                Toast.show(LF("%@ is open.", register.name))
                NotificationCenter.default.post(name: CashDeviceRegister.changed, object: nil)
                await device.load()
                announceDataChanged()
                startPayment()
            } catch {
                payForm.apply(error, known: ["openingCash": "opening-cash"])
            }
        }
    }

    private func submitPayment() {
        if let problem = tenders.problem(registerOpen: registerOpenToday) {
            Toast.error(problem)
            if tenders.wantsCash && !registerOpenToday {
                payForm.scrollTarget = nil
                payForm.scrollTarget = CashRegisterGate.scrollKey
            }
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                try await onSubmitPayment(
                    tenders.payments(),
                    CashReceiptEmailField.delivery(clientEmail: client?.ownerEmail, typed: email, send: sendReceipt, canSave: client != nil)
                )
            } catch is CashHandled {
                // Stepped back to sale with field validation marked.
            } catch {
                Toast.error(error, fallback: L("Could not complete the sale."))
            }
        }
    }
}

/// The payment step of the counter on iPad (web `PaymentSheet`), with the same guided daily register check.
struct CashCounterPaySheet: View {
    let total: Int
    let credit: Int
    let client: PickedClient?
    let petId: String?
    @ObservedObject var device: CashDeviceRegister
    var currency: String? = nil
    let automaticReceipts: Bool
    var startsWithRegisterPrompt: Bool = false
    let onSubmit: ([[String: Any?]], [String: Any?]) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @StateObject private var tenders = CashTenders()
    @StateObject private var form = FormState()
    @State private var checkingRegister = false
    @State private var working = false
    @State private var email = ""
    @State private var sendReceipt = false
    @State private var openingCash: Int?
    @State private var openingNote = ""
    @State private var openingUnreadable = false
    @State private var openingSeed = 0
    @State private var closingSession: CashSession?

    private var registerOpen: Bool { device.sessionId != nil && !device.stale }

    var body: some View {
        Group {
            if checkingRegister {
                let isStale = device.stale && device.session != nil
                ProviderModal(
                    title: isStale ? L("Close previous register first?") : LF("Open %@ for today?", device.register?.name ?? L("Register")),
                    subtitle: isStale
                        ? L("We recommend closing the earlier day’s register before starting today’s charges.")
                        : L("Open today’s register before charging so cash, card and transfer sales land in today’s close."),
                    systemImage: isStale ? "triangle-alert" : "lock-open",
                    accent: isStale ? .mango : .aqua,
                    isDirty: false,
                    form: form,
                    primaryTitle: isStale
                        ? L("Close previous register")
                        : LF("Open with %@ & charge", cashMoney(openingCash ?? 0, currency)),
                    isWorking: working,
                    cancelTitle: L("Back"),
                    secondaryActions: isStale ? [] : [
                        ModalAction(L("Skip (card/transfer)"), icon: "credit-card") { startPayment() }
                    ],
                    primaryIcon: isStale ? "lock" : "lock-open",
                    onPrimary: {
                        if isStale, let session = device.session {
                            closingSession = session
                        } else if let register = device.register {
                            openRegisterAndContinue(register)
                        } else {
                            startPayment()
                        }
                    }
                ) {
                    CashDailyRegisterStepBody(
                        device: device,
                        currency: currency,
                        openingCash: $openingCash,
                        openingNote: $openingNote,
                        unreadable: $openingUnreadable,
                        seed: openingSeed
                    )
                }
            } else {
                ProviderModal(
                    title: LF("Charge %@", cashMoney(total, currency)),
                    subtitle: L("Split it across methods if the customer pays part in cash and part by card."),
                    systemImage: "credit-card", accent: .aqua, isDirty: false, form: form,
                    primaryTitle: tenders.remaining > 0 && client != nil ? LF("Charge %@ · %@ on account", cashMoney(tenders.paid, currency), cashMoney(tenders.remaining, currency)) : L("Complete sale"),
                    isWorking: working, cancelTitle: L("Back"), primaryIcon: "banknote"
                ) {
                    submit()
                } content: {
                    if let client {
                        CashContextPills(client: client.name, linked: client.householdId != nil, pets: client.activePets.filter { $0.id == petId }.map(\.name))
                    }
                    CashTendersView(state: tenders, registerOpen: registerOpen)
                    CashRegisterGate(device: device, wantsCash: tenders.wantsCash)
                    CashReceiptEmailField(clientEmail: client?.ownerEmail, automatic: automaticReceipts, email: $email, send: $sendReceipt)
                }
            }
        }
        .sheet(item: $closingSession) { session in
            CashCloseShiftSheet(session: session) {
                Task {
                    await device.load()
                    prepareOpeningDefault()
                }
            }
        }
        .onAppear {
            if startsWithRegisterPrompt && !registerOpen {
                prepareOpeningDefault()
                checkingRegister = true
            } else {
                tenders.start(total: total, credit: credit, registerOpen: registerOpen, allowBalance: client != nil, currency: currency)
            }
        }
    }

    private func prepareOpeningDefault() {
        if let register = device.register {
            openingCash = register.lastCashLeft ?? register.defaultOpeningCash ?? 0
            openingNote = ""
            openingSeed += 1
        }
    }

    private func startPayment() {
        tenders.start(total: total, credit: credit, registerOpen: registerOpen, allowBalance: client != nil, currency: currency)
        withAnimation(.easeOut(duration: 0.2)) { checkingRegister = false }
    }

    private func openRegisterAndContinue(_ register: CashRegister) {
        if openingUnreadable {
            Toast.error(Money.unreadableMessage)
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                let _: EmptyResponse = try await API.post(
                    "/provider-store/registers/\(register.id)/open",
                    body: ["openingCash": openingCash ?? 0, "note": openingNote.nonEmpty]
                )
                Toast.show(LF("%@ is open.", register.name))
                NotificationCenter.default.post(name: CashDeviceRegister.changed, object: nil)
                await device.load()
                announceDataChanged()
                startPayment()
            } catch {
                form.apply(error, known: ["openingCash": "opening-cash"])
            }
        }
    }

    private func submit() {
        if let problem = tenders.problem(registerOpen: registerOpen) {
            Toast.error(problem)
            // With cash and no shift, what to do is further down: "Open".
            if tenders.wantsCash && !registerOpen {
                form.scrollTarget = nil
                form.scrollTarget = CashRegisterGate.scrollKey
            }
            return
        }
        working = true
        Task {
            defer { working = false }
            do {
                try await onSubmit(tenders.payments(), CashReceiptEmailField.delivery(clientEmail: client?.ownerEmail, typed: email, send: sendReceipt, canSave: client != nil))
                dismiss()
            } catch is CashHandled {
                dismiss()
            } catch {
                Toast.error(error, fallback: L("Could not complete the sale."))
            }
        }
    }
}

/// What the family paid (web `DoneSheet`): each bill settled with it, the receipt ready to
/// send, the sale's ticket and its PDF.
struct CashChargeDoneSheet: View {
    let done: CashChargeDone
    let settings: CashStoreSettings
    @Environment(\.dismiss) private var dismiss

    /// The sale and each bill this payment produced a receipt for.
    private var documents: [CashReceiptDocument] {
        var list: [CashReceiptDocument] = done.sale.map { [CashReceiptDocument(id: $0.id, folio: $0.folio)] } ?? []
        for bill in done.checkout?.invoices ?? [] where bill.paid > 0 && bill.id != done.sale?.id { list.append(CashReceiptDocument(id: bill.id, folio: bill.folio)) }
        return list
    }

    private var change: Int {
        if let checkout = done.checkout { return checkout.change }
        return done.sale?.payments.reduce(0) { $0 + ($1.changeAmount ?? 0) } ?? 0
    }

    var body: some View {
        ProviderModal(
            title: done.checkout.map { LF("Paid %@", cashMoney($0.paid, settings.currency)) } ?? LF("Sale %@", done.sale?.folio ?? ""),
            subtitle: change > 0 ? LF("Change to hand back: %@", cashMoney(change, settings.currency))
                : (done.checkout?.balanceLeft ?? 0) > 0 ? LF("%@ stays on their account.", cashMoney(done.checkout?.balanceLeft ?? 0, settings.currency))
                : done.stockMoved ? L("Paid. Stock is updated.") : L("Paid."),
            // The web's footer has no Cancel: "New sale" is the way out (a swipe closes it too).
            systemImage: "shopping-cart", accent: .aqua, primaryTitle: L("New sale"), primaryIcon: "plus", showsCancel: false, onPrimary: { dismiss() }
        ) {
            if let bills = done.checkout?.invoices, !bills.isEmpty {
                VStack(spacing: 6) {
                    ForEach(bills, id: \.id) { bill in
                        HStack(spacing: 12) {
                            HStack(spacing: 6) {
                                Glyph("file-text", size: 16).foregroundStyle(Theme.inkSoft)
                                Text(bill.folio).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                            }
                            Spacer(minLength: 8)
                            Text(cashMoney(bill.paid, settings.currency) + (bill.balance > 0 ? " · " + LF("%@ left", cashMoney(bill.balance, settings.currency)) : " · " + L("paid")))
                                .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                        }
                    }
                }
                .padding(16)
                .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            }
            CashReceiptReady(documents: documents, emailedTo: done.emailedTo, clientEmail: done.clientEmail, pdfSkip: done.sale?.id)
            if let sale = done.sale {
                CashReceiptView(sale: sale, footer: settings.receiptFooter)
                DocumentButton(title: L("Download PDF"), systemImage: "file-down", path: "/provider-store/sales/\(sale.id)/pdf", fileName: sale.folio, fullWidth: true)
            }
        }
    }
}

/// The open bills' words at the counter.
enum CashBills {
    static func sourceTitle(_ source: String) -> String {
        switch source {
        case "visit": L("Visit")
        case "stay": L("Stay")
        case "hospital": L("Hospitalization")
        case "store": L("Store")
        default: L("Other@source")
        }
    }
}

/// After the payment: the receipt is ready — where it was emailed (or that it wasn't),
/// each bill's PDF one tap away, and emailing it now or again (web: receipt-delivery.tsx ReceiptReady).
struct CashReceiptDocument: Identifiable, Hashable {
    let id: String
    let folio: String
}

struct CashReceiptReady: View {
    let documents: [CashReceiptDocument]
    let emailedTo: String?
    let clientEmail: String?
    /// A document whose PDF is shown elsewhere (the sale's, under its receipt).
    var pdfSkip: String? = nil
    @State private var sentTo: String?
    @State private var composing = false
    @State private var address = ""
    @State private var sending = false
    @State private var started = false

    var body: some View {
        if !documents.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Glyph("receipt-text", size: 16)
                        .foregroundStyle(Theme.inkStrong)
                        .frame(width: 36, height: 36)
                        .background(Theme.wash(Theme.butter, 55), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Receipt ready")).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong)
                        Text(sentTo.map { LF("Email requested for %@.", $0) } ?? (clientEmail?.nonEmpty != nil ? L("Not emailed.") : L("The client has no email.")))
                            .font(Theme.text(12, weight: sentTo != nil ? .semibold : .regular)).foregroundStyle(sentTo != nil ? Theme.blue : Theme.inkSoft)
                    }
                }
                FlowLayout(spacing: 8) {
                    // The sale's own PDF is under its receipt; the bills paid with it open here, made fresh.
                    ForEach(documents.filter { $0.id != pdfSkip }) { document in
                        DocumentButton(title: documents.count > 1 ? "\(L("Open PDF")) · \(document.folio)" : L("Open PDF"), systemImage: "external-link", path: "/provider-invoices/\(document.id)/pdf", fileName: document.folio) {
                            let _: EmptyResponse = try await API.post("/provider-invoices/\(document.id)/pdf")
                        }
                    }
                    if !composing {
                        PMButton(sentTo != nil ? L("Send again") : L("Email it"), systemImage: "mail", variant: .outline, size: .compact) { composing = true }
                    }
                }
                if composing {
                    HStack(alignment: .center, spacing: 8) {
                        PMTextField(L("Email for the receipt"), text: $address, prompt: L("name@example.com"), keyboard: .emailAddress, icon: "mail")
                        PMButton(L("Send"), systemImage: "send", size: .compact, isWorking: sending) { send() }
                            .disabled(!valid)
                        IconCircleButton(systemImage: "x", label: L("Cancel")) { composing = false }
                    }
                    if !address.isEmpty && !valid {
                        Text(L("That email doesn’t look right.")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.destructive)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .onAppear {
                guard !started else { return }
                started = true
                sentTo = emailedTo
                address = emailedTo ?? clientEmail ?? ""
            }
        }
    }

    private var valid: Bool { address.trimmingCharacters(in: .whitespaces).range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil }

    private func send() {
        let to = address.trimmingCharacters(in: .whitespaces)
        guard valid else { return }
        sending = true
        Task {
            defer { sending = false }
            do {
                struct Delivery: Decodable { let deliveryStatus: String? }
                var queued = false
                var failed = false
                for document in documents {
                    let result: Delivery = try await API.post("/provider-invoices/\(document.id)/send-receipt", body: ["email": to, "save": clientEmail?.nonEmpty == nil])
                    if result.deliveryStatus == "failed" { failed = true }
                    else if result.deliveryStatus == "queued" { queued = true }
                }
                if failed {
                    Toast.error(L("The receipt couldn’t be sent."))
                } else {
                    sentTo = to
                    composing = false
                    Toast.show(queued ? LF("Email queued for %@.", to) : LF("Email accepted for delivery to %@.", to))
                }
            } catch {
                Toast.error(error, fallback: L("The receipt couldn’t be sent."))
            }
        }
    }
}
