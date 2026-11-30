//
//  SetupView.swift
//  PawMiawNegocios
//
//  The setup's page: "Paso 2 de 5", the step's title and words, its parts, and
//  Back / Next pinned at the bottom (web setup/setup-step-frame.tsx). Shown by
//  the gate in place of the workspace until the server says setup is done.
//  Someone who can't edit the workspace reads "Tu espacio está casi listo".
//

import SwiftUI

struct OnboardSetupView: View {
    let workspace: ProviderWorkspace
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @StateObject private var model = OnboardSetupModel()
    @StateObject private var form = FormState()
    @State private var pickingZone = false
    @State private var unreadableAmount = false

    var body: some View {
        NavigationStack {
            Group {
                if !store.can(.workspaceEdit) {
                    almostReady
                } else if let state = model.state {
                    page(state)
                } else if let error = model.loadError {
                    PageScroll {
                        ErrorState(message: error) { await model.load() }
                        accountButtons
                    }
                } else {
                    LoadingState().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.canvas.ignoresSafeArea())
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        .task(id: store.can(.workspaceEdit)) { if model.state == nil, store.can(.workspaceEdit) { await model.load() } }
        // Presented from the setup's root, so the drafts never reset when it opens.
        .sheet(isPresented: $pickingZone) {
            let device = TimeZone.current.identifier
            let suggestions = [model.suggestedZone, model.countryZone, device].compactMap { $0 }
            PlacesTimeZonePicker(selection: model.timezone, suggestions: suggestions, notes: zoneNotes(device: device)) { zone in
                model.timezone = zone
                form.clear("timezone")
            }
        }
    }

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

    private func page(_ state: OnboardSetupState) -> some View {
        PageScroll(refresh: nil) {
            FormScroll(form: form) {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    switch model.step {
                    case .region: OnboardRegionStep(model: model, form: form)
                    case .business:
                        if model.pane == .details { OnboardDetailsStep(model: model, form: form) } else { OnboardServicesStep(model: model, form: form) }
                    case .location: OnboardLocationStep(model: model, form: form) { pickingZone = true }
                    case .work: OnboardWorkStep(model: model, form: form)
                    }
                    accountButtons.padding(.top, 12)
                }
            }
        }
        // Each step and section opens at its top: a page of its own, not the last one scrolled.
        .id("\(model.step.number)-\(model.pane == .services)")
        .onPreferenceChange(UnreadableAmounts.self) { unreadableAmount = $0 }
        // What scrolls never shows under the clock.
        .safeAreaInset(edge: .top, spacing: 0) { Theme.canvas.frame(height: 0).background(Theme.canvas.ignoresSafeArea(edges: .top)) }
        .safeAreaInset(edge: .bottom) { footer(state) }
        .animation(.easeOut(duration: 0.2), value: model.step)
        .onChange(of: model.step) { _, _ in form.errors = [:] }
        .onChange(of: model.pane) { _, _ in form.errors = [:] }
    }

    private var titles: (title: String, text: String) {
        switch model.step {
        case .region:
            return (L("Country and money"), L("The currency you charge in, your sales tax, and the language your clients get emails in. We suggest them from your country; you confirm."))
        case .business:
            return model.pane == .details
                ? (L("Your business"), L("Give your business a name, add its contact details, and choose the kinds of care you offer."))
                : (L("Your services"), L("Choose your services and their duration. You can add prices now or later."))
        case .location:
            return (L("Your main location"), L("Add your address, choose your time zone and set the hours families can visit."))
        case .work:
            let areas = model.placeAreas
            if !areas.isEmpty { return (OnboardSetupModel.spaceWords(areas).title, L("Where you see pets, and how many fit at once.")) }
            return model.hasVisits
                ? (L("How you work"), L("So you are never booked with more pets than you can take at once."))
                : (L("Your stays"), L("Check-in times and the rooms pets stay in."))
        }
    }

    private var header: some View {
        let number = model.step.number
        let words = titles
        return VStack(alignment: .leading, spacing: 10) {
            Image("Wordmark").resizable().scaledToFit().frame(height: 24)
                .padding(.bottom, 4)
            HStack(spacing: 8) {
                // The step's two sections are named by the switch under the title.
                Eyebrow(LF("Step %@ of %d", "\(number)", OnboardStep.total), color: Theme.blue)
                Spacer(minLength: 8)
                Text(workspace.name).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft).lineLimit(1)
            }
            ProgressBar(value: Double(number - 1) / Double(OnboardStep.total), label: L("Workspace setup progress"))
            Text(words.title).font(.brandHeading(30, relativeTo: .largeTitle)).foregroundStyle(Theme.inkStrong)
            Text(words.text).font(Theme.text(16)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            if model.step == .business {
                Segmented(options: [
                    .init(value: OnboardSetupModel.Pane.details, title: L("Details"), icon: model.pane == .services ? "check" : nil),
                    .init(value: OnboardSetupModel.Pane.services, title: L("Services")),
                ], selection: Binding(get: { model.pane }, set: { pane in
                    // Services open through Next, so the details are saved first.
                    if pane == .details { model.pane = .details } else if model.pane == .details { advance() }
                }), look: .raised, label: L("Business setup sections"), fill: true)
                .disabled(model.saving)
            }
        }
    }

    private func footer(_ state: OnboardSetupState) -> some View {
        let first = model.step == .region
        let nextTitle: String = switch model.step {
        case .region: L("Confirm and continue")
        case .business: model.pane == .details ? L("Continue to services") : L("Save and continue")
        case .location: L("Save and continue")
        case .work: L("Finish and open my workspace")
        }
        let blocked = model.step == .region && state.canEditRegion == false
        return VStack(spacing: 8) {
            if blocked {
                Text(L("Only the owner or someone who manages billing can set the money. Ask them to finish this step."))
                    .font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 12) {
                if !first {
                    PMButton(L("Back"), systemImage: "arrow-left", variant: .outline, fullWidth: true) {
                        Task { await model.back() }
                    }
                    .disabled(model.saving)
                }
                PMButton(model.saving ? L("Saving…") : nextTitle, trailingIcon: model.step == .work ? nil : "arrow-right",
                         variant: .primary, fullWidth: true, isWorking: model.saving) { advance() }
                    .disabled(blocked || (model.step == .business && model.catalog == nil && model.pane == .services))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 820)
        .frame(maxWidth: .infinity)
        .background { Rectangle().fill(Theme.surface).ignoresSafeArea(edges: .bottom) }
        .overlay(alignment: .top) { Rectangle().fill(Theme.borderSoft).frame(height: 1) }
    }

    private func advance() {
        guard !model.saving else { return }
        if unreadableAmount { Toast.error(Money.unreadableMessage); return }
        Task { _ = await model.next(form: form) }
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

// MARK: - A part of a step (web setup-parts.tsx `SetupBlock`)

struct OnboardBlock<Content: View>: View {
    let icon: String
    var accent: Color = Theme.lime
    let title: String
    var required: Bool = false
    var hint: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        Card(padding: 20, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(icon: icon, accent: accent, size: 40, iconSize: 18, ink: .strong, washPercent: 45)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(title).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                        if required { Text("*").font(.brandText(16, weight: .bold)).foregroundStyle(Theme.coral) }
                    }
                    if let hint { Text(hint).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }
            content()
        }
    }
}

/// How many: − n + (web setup-parts.tsx `CountStepper`).
struct OnboardCountStepper: View {
    @Binding var value: Int
    var range: ClosedRange<Int> = 1...10
    let label: String

    var body: some View {
        HStack(spacing: 12) {
            IconCircleButton(systemImage: "minus", label: LF("%@: one less", label), tint: Theme.inkStrong) { value = max(range.lowerBound, value - 1) }
                .disabled(value <= range.lowerBound)
            Text("\(value)").font(.brandHeading(22, relativeTo: .title2)).foregroundStyle(Theme.inkStrong).monospacedDigit()
                .frame(minWidth: 28)
                .accessibilityLabel(LF("%1$@: %2$d", label, value))
            IconCircleButton(systemImage: "plus", label: LF("%@: one more", label), tint: Theme.inkStrong) { value = min(range.upperBound, value + 1) }
                .disabled(value >= range.upperBound)
        }
    }
}

// MARK: - Step 2: country and money (web setup/region-step.tsx)

struct OnboardRegionStep: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState

    var body: some View {
        let preset = model.countries.first { $0.country == model.country }
        OnboardBlock(icon: "wallet-cards", accent: Theme.lime, title: L("Where you work and how you charge")) {
            CountryField(code: model.country, key: "country",
                         hint: model.country.isEmpty || preset != nil ? L("We fill in its usual currency, tax and language. Check each one.") : L("No preset for this country yet. Choose your currency, tax and client language below."),
                         form: form) { model.pick(country: $0) }
            if model.currencyLocked {
                FormField(label: L("Currency")) {
                    HStack(spacing: 8) { Glyph("lock", size: 16); Text(model.currency) }
                        .font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong).frame(maxWidth: .infinity, alignment: .leading).fieldChrome()
                }
                Text(LF("Everything the business charges is in %@. Now that money has been recorded in it, it no longer changes.", model.currency))
                    .font(Theme.captionFont).foregroundStyle(Theme.inkSoft)
            } else {
                MenuField(label: L("Currency"), options: Array(Set(TeamRegion.currencies + model.countries.compactMap(\.currency) + [model.currency])).sorted().map { ($0, $0) },
                          selection: $model.currency, key: "currency", form: form, required: true)
                Text(L("Everything is charged in it. It is fixed once you record your first bill.")).font(Theme.captionFont).foregroundStyle(Theme.inkSoft)
            }
            PMTextField(L("Sales tax"), text: $model.tax, key: "tax", form: form, hint: L("The standard rate (IVA, VAT). 0 if you don't charge it."), keyboard: .decimalPad, required: true, suffix: "%")
            ToggleRow(title: L("My prices already include tax"),
                      subtitle: model.included ? L("A price of 100 is what the client pays; the tax is inside it.") : L("The tax is added on top of each price."),
                      isOn: $model.included)
            FormField(label: L("Language of emails to your clients"), hint: L("Used when a client hasn't chosen one."), required: true) {
                ChoiceCards(options: [("es", "Español", nil), ("en", "English", nil)], selection: $model.language)
            }
            MoneyField(label: L("Warn me when the cash count is off by more than"), cents: $model.cashAlert, key: "cash", form: form,
                       hint: L("When a register closes off by more, it asks for a note and tells the owners. Leave empty for no warning."), optional: true, currency: model.currency)
        }
        .disabled(model.saving || model.state?.canEditRegion == false)
        .onChange(of: model.currency) { _, _ in model.suggestAlert() }
    }
}

// MARK: - Step 3: the business, its details (web setup/business-step.tsx)

struct OnboardDetailsStep: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState

    var body: some View {
        if let person = model.person {
            OnboardBlock(icon: "user-round", accent: Hue.sky.color, title: L("Your details"),
                         hint: L("You, the person using PawMiaw: how your team and families see you on each visit. What comes after is your business.")) {
                PMTextField(L("Your name"), text: $model.personName, key: "personName", form: form, capitalization: .words, required: true)
                PMTextField(L("Your phone"), text: $model.personPhone, key: "personPhone", form: form, keyboard: .phonePad, optional: true)
                FormField(label: L("Your email"), hint: L("The one you sign in with. It identifies your account and is not changed here.")) {
                    Text(person.email ?? "").foregroundStyle(Theme.inkSoft).frame(maxWidth: .infinity, alignment: .leading).fieldChrome()
                }
            }
        }
        OnboardBlock(icon: "image-plus", accent: Theme.lime, title: L("Name and logo")) {
            PhotoField(label: L("Your logo"), hint: L("JPG, PNG or WebP · up to 3 MB"), currentURL: model.state?.business?.logoUrl, draft: $model.logo,
                       shape: .rounded, addTitle: L("Add a logo"), changeTitle: L("Change logo"), removeTitle: L("Remove the logo"),
                       removedNote: L("The logo is removed when you continue."))
            PMTextField(L("Business name"), text: $model.name, key: "name", form: form, prompt: L("e.g. Veterinaria Sol"), capitalization: .words, required: true)
        }
        OnboardBlock(icon: "mail", accent: Theme.aqua, title: L("How families reach your business")) {
            PMTextField(L("Email"), text: $model.email, key: "email", form: form, keyboard: .emailAddress, capitalization: .never, required: true)
            PMTextField(L("Phone"), text: $model.phone, key: "phone", form: form, hint: L("With the country code, like +52 55 1234 5678."), keyboard: .phonePad, optional: true)
        }
        OnboardBlock(icon: "paw-print", accent: Theme.mango, title: L("What do you offer?"), required: true) {
            let cards = model.catalog?.categories ?? []
            if cards.isEmpty {
                LoadingState()
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12, alignment: .top)], spacing: 12) {
                    ForEach(cards, id: \.id) { card in categoryCard(card) }
                }
                .id("categories")
                if let error = form.error("categories") {
                    Text(error).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.coral)
                }
            }
        }
        .disabled(model.saving)
    }

    private func categoryCard(_ card: TeamServiceCatalog.Category) -> some View {
        let on = model.categories.contains(card.id)
        let hue = Hue.category(card.id).color
        let invalid = form.error("categories") != nil
        return Button {
            model.toggle(category: card.id)
            form.clear("categories")
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Glyph(TeamServicesSection.icon(card.id), size: 20).foregroundStyle(Theme.inkStrong)
                    .frame(width: 40, height: 40).background(Theme.wash(hue, 45), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.label ?? card.id).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    if let description = card.description { Text(description).font(Theme.text(12)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 0)
                Tick(on: on, style: .choice)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 80, alignment: .topLeading)
            .background(on ? AnyShapeStyle(Theme.wash(hue, 18)) : AnyShapeStyle(Theme.surface), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(on ? Theme.blue : (invalid ? Theme.coral : Theme.borderSoft), lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Step 3.1: the business, its services

struct OnboardServicesStep: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState

    var body: some View {
        let cards = (model.catalog?.categories ?? []).filter { model.categories.contains($0.id) }
        let selected = cards.reduce(0) { sum, card in sum + model.catalogServices(card.id).filter { model.services[$0.id]?.offered ?? false }.count }
        let missing = Set(model.categoriesWithoutServices)
        if model.catalog == nil {
            LoadingState()
        } else {
            HStack {
                Text(LP(selected, "%d service selected", "%d services selected")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Spacer()
                Text(LF("Prices in %@", model.state?.region?.currency ?? model.currency)).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            }
            .id("services")
            if let error = form.error("services") {
                NoticeCard(tone: .problem, title: error)
            }
            ForEach(cards, id: \.id) { card in
                categoryServices(card, none: missing.contains(card.id))
            }
        }
    }

    private func categoryServices(_ card: TeamServiceCatalog.Category, none: Bool) -> some View {
        let own = model.catalogServices(card.id)
        let count = own.filter { model.services[$0.id]?.offered ?? false }.count
        let hue = Hue.category(card.id).color
        let label = card.label ?? card.id
        return Card(padding: 16, tint: none && form.error("services") != nil ? Theme.coral : nil) {
            HStack(spacing: 8) {
                Glyph(TeamServicesSection.icon(card.id), size: 16).foregroundStyle(Theme.inkStrong)
                    .frame(width: 32, height: 32).background(Theme.wash(hue, 45), in: Circle())
                Text(label).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Spacer(minLength: 8)
                Text(LF("%1$d of %2$d selected", count, own.count))
                    .font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                    .padding(.horizontal, 12).padding(.vertical, 4)
                    .background(Theme.surfaceMuted, in: Capsule())
            }
            if OnboardSetupModel.stayOnly.contains(card.id) {
                Text(L("Nights and days are charged at each space's rate, in Stays. Tick a service only if you also book it as an appointment, like an assessment."))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            }
            if none {
                Text(LF("Tick at least one %1$@ service, or switch %2$@ off. It can’t be saved with none.", label, label))
                    .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.coral)
            }
            VStack(spacing: 8) {
                ForEach(own, id: \.id) { service in serviceRow(service) }
            }
        }
    }

    private func serviceRow(_ service: TeamServiceCatalog.Service) -> some View {
        let draft = model.services[service.id]
        let ticked = draft?.offered ?? false
        let minutes = draft?.minutes ?? service.defaultMinutes
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                model.setService(service, offered: !ticked)
                form.clear("services")
            } label: {
                HStack(alignment: .center, spacing: 10) {
                    Tick(on: ticked, style: .checkbox)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.label).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.leading)
                        if let description = service.description.nonEmpty { Text(description).font(Theme.text(12)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.leading) }
                    }
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(ticked ? .isSelected : [])
            if ticked {
                HStack(alignment: .top, spacing: 12) {
                    MenuField(label: L("Duration"), options: TeamHours.withSaved(TeamHours.durationOptions, minutes).map { ($0, TeamServicesSection.minutesLabel($0)) },
                              selection: Binding(get: { minutes }, set: { model.setService(service, minutes: $0) }))
                    MoneyField(label: L("Price"), cents: Binding(get: { model.services[service.id]?.price }, set: { model.setService(service, price: .some($0)) }), optional: true)
                }
            }
        }
        .padding(10)
        .background(ticked ? AnyShapeStyle(Theme.wash(Hue.sky.color, 18)) : AnyShapeStyle(Theme.surface), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(ticked ? Theme.blue.opacity(0.3) : Theme.borderSoft, lineWidth: 1))
        .disabled(model.saving)
    }
}
