//
//  SetupView.swift
//  PawMiawNegocios
//
//  The setup's page: the same short header and one big button as every drawer
//  (`ProviderModal` as a page), its bars Money · Business · Services ·
//  Location · Spaces, and what is still missing said where the button will be.
//  Shown by the gate in place of the workspace until the server says setup is
//  done; then the ready page (SetupReady.swift). Someone who can't edit the
//  workspace reads "Your workspace is almost ready".
//

import SwiftUI

struct OnboardSetupView: View {
    let workspace: ProviderWorkspace
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = OnboardSetupModel()
    @StateObject private var form = FormState()
    @State private var pickingZone = false
    @State private var leaving = false

    var body: some View {
        Group {
            if !store.can(.workspaceEdit) {
                almostReady
            } else if model.ready {
                OnboardReadyPage(workspace: workspace, name: model.state?.business?.name ?? workspace.name, unpriced: model.hasUnpriced, staysOnly: model.staysOnly)
            } else if model.state != nil {
                page
            } else if let error = model.loadError {
                PageScroll {
                    ErrorState(message: error) { await load() }
                    accountButtons
                }
            } else {
                LoadingState().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface.ignoresSafeArea())
            }
        }
        .task(id: store.can(.workspaceEdit)) { if model.state == nil, store.can(.workspaceEdit) { await load() } }
        // Presented from the setup's root, so the drafts never reset when it opens.
        .sheet(isPresented: $pickingZone) {
            let device = TimeZone.current.identifier
            let suggestions = [model.suggestedZone, model.countryZone, device].compactMap { $0 }
            PlacesTimeZonePicker(selection: model.timezone, suggestions: suggestions, notes: zoneNotes(device: device)) { zone in
                model.timezone = zone
                form.clear("timezone")
            }
        }
        .onboardLeave($leaving)
    }

    private func load() async { await model.load(user: session.user?.id, clinicId: workspace.clinicId) }

    private func zoneNotes(device: String) -> [String: String] {
        var notes: [String: String] = [device: L("This device’s time zone")]
        if let suggested = model.suggestedZone {
            let country = model.state?.region?.country.flatMap { CountryPicker.name($0) }
            notes[suggested] = country.map { LF("Suggested for %@", $0) } ?? L("Suggested by this device")
        }
        if let zone = model.countryZone, notes[zone] == nil, let country = model.state?.region?.country.flatMap({ CountryPicker.name($0) }) {
            notes[zone] = country
        }
        return notes
    }

    // MARK: The page

    private var page: some View {
        ProviderModal(title: title, form: form, primaryTitle: model.page == .spaces ? L("Open my business") : L("Continue"), isWorking: model.saving,
                      cancelTitle: L("Leave"), steps: ModalSteps(OnboardPage.names, current: model.page.bar),
                      onBack: model.page == .money ? nil : { go { await model.back() } },
                      primaryHint: model.saving ? nil : model.missing?.text, onHint: { form.scrollTarget = model.missing?.field }, onCancel: { leaving = true },
                      onPrimary: { go { await model.next(form: form) } }) {
            Group {
                switch model.page {
                case .money: OnboardMoneyPage(model: model, form: form)
                case .business: OnboardBusinessPage(model: model, form: form)
                case .services: OnboardServicesPage(model: model, form: form)
                case .location: OnboardLocationPage(model: model, form: form) { pickingZone = true }
                case .spaces: OnboardSpacesPage(model: model, form: form)
                }
            }
            .disabled(model.saving)
        }
        .environment(\.modalAsPage, true)
        .onChange(of: model.page) { _, _ in form.errors = [:] }
    }

    private var title: String {
        switch model.page {
        case .money: L("Country and money")
        case .business: L("Your business")
        case .services: L("Your services")
        case .location: L("Where and when")
        case .spaces:
            !model.placeAreas.isEmpty ? OnboardSetupModel.spaceWords(model.placeAreas).title : model.hasVisits ? L("How you work") : L("Your stays")
        }
    }

    private func go(_ action: @escaping () async -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        Task { await action() }
    }

    @ViewBuilder private var accountButtons: some View {
        if store.workspaces.count > 1 {
            PMButton(L("Choose another business"), systemImage: "arrow-left-right", variant: .outline, fullWidth: true) { store.leaveToChooser() }
        }
        PMButton(L("Sign out"), systemImage: "log-out", variant: .ghost, fullWidth: true) { Task { await session.signOut() } }
    }

    /// Everyone but whoever edits the workspace (web provider-setup.tsx).
    private var almostReady: some View {
        PageScroll(refresh: { await store.load() }) {
            Image("Wordmark").resizable().scaledToFit().frame(height: 28).frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Card(padding: 20) {
                HStack(spacing: 12) {
                    IconBadge(icon: "wrench", accent: Theme.blue, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Your workspace is almost ready")).font(.brandHeading(22, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
                        Text(workspace.name).font(.brandText(14, weight: .medium)).foregroundStyle(Theme.inkSoft)
                    }
                }
                Text(L("Your workspace owner needs to finish setting it up: the business, money, main location and how you work. You can return here once setup is complete."))
                    .font(.brandText(15)).foregroundStyle(Theme.inkSoft)
                PMButton(L("Check again"), variant: .outline, fullWidth: true) { Task { await store.load() } }
            }
            accountButtons
        }
    }
}

// MARK: - Leaving

/// "Finish later?": what is saved stays; the ways out are signing out or another business.
private struct OnboardLeave: ViewModifier {
    @Binding var asking: Bool
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore

    func body(content: Content) -> some View {
        content.sheet(isPresented: $asking) {
            ProviderModal(title: L("Finish later?"), subtitle: L("What you saved stays. You'll come back to this step."), systemImage: "clock", accent: .aqua,
                          cancelTitle: L("Keep going"), secondaryActions: actions, showsBody: false) { EmptyView() }
        }
    }

    private var actions: [ModalAction] {
        var all = [ModalAction(L("Sign out"), icon: "log-out") { asking = false; Task { await session.signOut() } }]
        if store.workspaces.count > 1 {
            all.insert(ModalAction(L("Choose another business"), icon: "arrow-left-right") { asking = false; store.leaveToChooser() }, at: 0)
        }
        return all
    }
}

extension View {
    /// Asks "Finish later?" over setup or the plans.
    func onboardLeave(_ asking: Binding<Bool>) -> some View { modifier(OnboardLeave(asking: asking)) }
}

// MARK: - The page's layout

/// The page's one short line, at its top.
struct OnboardLine: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text).font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A page's questions: one column on a phone, two where there is room (an iPad, an open folding
/// phone). One layout for both, so unfolding never loses what is being typed.
struct OnboardColumns<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing
    @State private var wide = false

    var body: some View {
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 40)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 24))
        layout {
            FormFlow { leading() }
            if Trailing.self != EmptyView.self {
                if !wide { StitchedDivider() }
                FormFlow { trailing() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: Bool.self) { $0.size.width >= 660 } action: { wide = $0 }
    }
}

/// A quiet link at the end of a question's title ("Change", "Edit hours").
struct OnboardLink: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blueText)
                .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Money: the country, and what comes with it

private struct OnboardMoneyPage: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState

    var body: some View {
        OnboardColumns {
            FormBlock(hue: .mint, title: L("Where is your business?"), systemImage: "earth") {
                CountryField(code: model.country, key: "country", form: form) { model.pick(country: $0) }
            }
        } trailing: {
            if !model.country.isEmpty {
                if model.editingMoney { fields } else { summary }
            }
        }
        .disabled(model.state?.canEditRegion == false)
        .onChange(of: model.currency) { _, _ in model.suggestAlert() }
    }

    private var summary: some View {
        FormBlock(question: .price, title: L("We’ll use")) {
            OnboardLink(title: L("Change")) { withAnimation(.easeOut(duration: 0.2)) { model.editingMoney = true } }
        } content: {
            FormFacts([
                FormFact(L("Currency"), value: model.currency, icon: "coins"),
                FormFact(L("Sales tax"), value: taxText, icon: "percent"),
                FormFact(L("Emails to clients"), value: model.language == "es" ? "Español" : "English", icon: "mail"),
            ])
            fixedNote
        }
    }

    private var taxText: String {
        guard (model.taxBps ?? 0) > 0 else { return "0%" }
        return LF(model.included ? "%@, included in your prices" : "%@, added to your prices", model.tax + "%")
    }

    private var fixedNote: some View {
        Text(model.currencyLocked ? LF("Your bills are in %@, so it no longer changes.", model.currency) : L("The currency is fixed after your first bill."))
            .font(Theme.text(13)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
    }

    private var fields: some View {
        FormBlock(question: .price, title: L("We’ll use")) {
            if model.currencyLocked {
                FormFacts([FormFact(L("Currency"), value: model.currency, icon: "lock")])
            } else {
                MenuField(label: L("Currency"), options: Array(Set(TeamRegion.currencies + model.countries.compactMap(\.currency) + [model.currency])).sorted().map { ($0, $0) },
                          selection: $model.currency, key: "currency", form: form, icon: "coins")
            }
            fixedNote
            PMTextField(L("Sales tax"), text: $model.tax, key: "tax", form: form, hint: L("The usual rate. 0 if you don’t charge it."), keyboard: .decimalPad, suffix: "%")
            ToggleRow(title: L("My prices already include tax"),
                      subtitle: model.included ? L("A price of 100 is what the client pays.") : L("The tax is added on top of each price."),
                      isOn: $model.included)
            FormField(label: L("Emails to clients")) {
                ChoiceCards(options: [("es", "Español", nil), ("en", "English", nil)], selection: $model.language)
            }
        }
    }
}

// MARK: - Business: its name, what it offers, how to reach it, and you

private struct OnboardBusinessPage: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        OnboardColumns {
            FormBlock(hue: .butter, title: L("Name and logo"), systemImage: "store") {
                PMTextField(L("Business name"), text: $model.name, key: "name", form: form, prompt: L("e.g. Veterinaria Sol"), capitalization: .words)
                PhotoField(label: L("Your logo"), currentURL: model.state?.business?.logoUrl, draft: $model.logo,
                           shape: .rounded, addTitle: L("Add a logo"), changeTitle: L("Change logo"), removeTitle: L("Remove the logo"),
                           removedNote: L("The logo is removed when you continue."), cut: .logo)
            }
            FormBlock(hue: .lavender, title: L("What do you offer?"), systemImage: "paw-print") { offers }
        } trailing: {
            FormBlock(question: .contact, title: L("How families reach you")) {
                PMTextField(L("Email"), text: $model.email, key: "email", form: form, keyboard: .emailAddress, capitalization: .never)
                PhoneField(L("Phone"), phone: $model.phone, key: "phone", form: form, optional: true)
            }
            if model.person != nil {
                FormBlock(question: .who, title: L("You")) {
                    PMTextField(L("Your name"), text: $model.personName, key: "personName", form: form, capitalization: .words)
                    PhoneField(L("Your phone"), phone: $model.personPhone, key: "personPhone", form: form, optional: true)
                }
            }
        }
    }

    @ViewBuilder private var offers: some View {
        let cards = model.catalog?.categories ?? []
        if cards.isEmpty {
            ErrorState(message: L("We couldn’t load the services.")) { await model.loadCatalog() }
        } else {
            // Large text: one a row, so no word is cut in two.
            FilledGrid(minimum: typeSize.isAccessibilitySize ? 260 : sizeClass == .compact ? 140 : 170, fills: true) {
                ForEach(cards, id: \.id) { card in
                    FormChoice(title: card.label ?? card.id, detail: sizeClass == .compact ? nil : card.description, icon: TeamServicesSection.icon(card.id), hue: Hue.category(card.id),
                               selected: model.categories.contains(card.id), multiple: true, invalid: form.error("categories") != nil) {
                        model.toggle(category: card.id)
                        form.clear("categories")
                    }
                    .over()
                }
            }
            .id("categories")
            if let error = form.error("categories") { FieldError(error) }
        }
    }
}

// MARK: - Services: what is ticked, how long it takes and what it costs

private struct OnboardServicesPage: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    @State private var wide = false

    var body: some View {
        let kinds = model.offeredCategories
        if model.catalog == nil {
            ErrorState(message: L("We couldn’t load the services.")) { await model.loadCatalog() }
        } else {
            // Stays have no usual ones to tick.
            OnboardLine(kinds.allSatisfy(OnboardSetupModel.stayOnly.contains) ? L("Prices can wait.") : L("We ticked the usual ones. Prices can wait."))
            let halves = Self.halves(kinds) { model.catalogServices($0).count }
            if halves.1.isEmpty {
                FormFlow { ForEach(halves.0, id: \.self) { kind($0) } }
            } else {
                OnboardColumns {
                    ForEach(halves.0, id: \.self) { kind($0) }
                } trailing: {
                    ForEach(halves.1, id: \.self) { kind($0) }
                }
            }
        }
    }

    /// The kinds in order, cut where the two columns come out closest in length.
    static func halves(_ kinds: [String], size: (String) -> Int) -> ([String], [String]) {
        guard kinds.count > 1 else { return (kinds, []) }
        let sizes = kinds.map { size($0) + 2 }, all = sizes.reduce(0, +)
        let cut = (1..<kinds.count).min { a, b in
            abs(all - 2 * sizes[..<a].reduce(0, +)) < abs(all - 2 * sizes[..<b].reduce(0, +))
        } ?? 1
        return (Array(kinds[..<cut]), Array(kinds[cut...]))
    }

    private func kind(_ id: String) -> some View {
        let own = model.catalogServices(id)
        let error = form.error("services-\(id)")
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        return FormBlock(hue: Hue.category(id), title: model.categoryName(id),
                         hint: OnboardSetupModel.stayOnly.contains(id) ? L("Nights and days are set in Stays. Tick only what you also book as a visit.") : nil,
                         systemImage: TeamServicesSection.icon(id)) {
            VStack(spacing: 0) {
                ForEach(Array(own.enumerated()), id: \.element.id) { index, service in
                    if index > 0 { Rectangle().fill(Theme.borderSoft).frame(height: 1) }
                    OnboardServiceRow(model: model, service: service) { form.clear("services-\(id)") }
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(error == nil ? Theme.borderSoft : Theme.destructive, lineWidth: Theme.borderWidth))
            .id("services-\(id)")
            if let error { FieldError(error) }
        }
    }
}

/// One service in one line: its tick, its name, and for a ticked one "1 h · Add price", which opens
/// its length and price under it (one open at a time).
private struct OnboardServiceRow: View {
    @ObservedObject var model: OnboardSetupModel
    let service: TeamServiceCatalog.Service
    let touched: () -> Void

    var body: some View {
        let draft = model.services[service.id]
        let ticked = draft?.offered ?? false
        let minutes = draft?.minutes ?? service.defaultMinutes
        let open = ticked && model.openService == service.id
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    model.setService(service, offered: !ticked)
                    if ticked, open { model.openService = nil }
                    touched()
                } label: {
                    HStack(spacing: 12) {
                        Tick(on: ticked, style: .checkbox)
                        Text(service.label).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(ticked ? .isSelected : [])
                if ticked {
                    Button {
                        withAnimation(.easeOut(duration: 0.2)) { model.openService = open ? nil : service.id }
                    } label: {
                        HStack(spacing: 4) {
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(SchedDay.duration(minutes)).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                                Text(price(draft?.price)).font(Theme.text(13, weight: .bold)).foregroundStyle((draft?.price ?? 0) > 0 ? Theme.inkStrong : Theme.blueText)
                            }
                            .lineLimit(1).fixedSize()
                            Glyph("chevron-down", size: 16).foregroundStyle(Theme.inkSoft).rotationEffect(.degrees(open ? 180 : 0))
                        }
                        .frame(minWidth: 44, minHeight: 52)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(LF("Length and price of %@", service.label))
                }
            }
            if open {
                HStack(alignment: .top, spacing: 12) {
                    MenuField(label: L("Duration"), options: TeamHours.withSaved(TeamHours.durationOptions, minutes).map { ($0, SchedDay.duration($0)) },
                              selection: Binding(get: { minutes }, set: { model.setService(service, minutes: $0) }))
                    MoneyField(label: L("Price"), cents: Binding(get: { model.services[service.id]?.price }, set: { model.setService(service, price: .some($0)) }),
                               optional: true, currency: model.state?.region?.currency)
                }
                .padding(.bottom, 12)
            }
        }
        .padding(.horizontal, 12)
        .background(ticked ? AnyShapeStyle(Theme.wash(Hue.sky.color, 14)) : AnyShapeStyle(Theme.surface))
    }

    private func price(_ cents: Int?) -> String {
        guard let cents, cents > 0 else { return L("Add price") }
        return Money.short(cents, currency: model.state?.region?.currency)
    }
}
