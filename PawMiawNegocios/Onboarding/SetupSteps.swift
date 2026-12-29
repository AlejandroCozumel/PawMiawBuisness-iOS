//
//  SetupSteps.swift
//  PawMiawNegocios
//
//  Setup's last two screens: where and when (the address, the time zone as one
//  quiet row, the week from a preset; web setup/location-step.tsx) and the
//  spaces (rooms or how many pets at once, the stays' times and spaces, online
//  booking; web setup/work-step.tsx).
//

import SwiftUI

// MARK: - Where and when

struct OnboardLocationPage: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    let pickZone: () -> Void

    private var presets: [OptionCard<OnboardSetupModel.WeekPreset>] {
        [
            OptionCard(.weekdays, title: L("Office hours"), description: L("Monday to Friday, 9:00 to 17:00"), icon: "briefcase-business", hue: .sky),
            OptionCard(.split, title: L("With a lunch break"), description: L("Mon–Fri 9–14 and 16–20, Saturday 10–14"), icon: "coffee", hue: .butter),
            OptionCard(.everyDay, title: L("Every day"), description: L("Monday to Sunday, 9:00 to 18:00"), icon: "calendar-days", hue: .mint),
        ]
    }

    var body: some View {
        OnboardColumns {
            FormBlock(question: .where, title: L("Your address")) {
                PMTextField(L("Address or area"), text: $model.address, key: "address", form: form, prompt: L("e.g. Av. Juárez 10, Centro, CDMX"),
                            hint: L("If you only visit homes, the area you cover."), capitalization: .words)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Glyph("clock-3", size: 16).foregroundStyle(Theme.inkSoft)
                        Text(model.timezone.isEmpty ? L("Choose the time zone") : LF("%@ time", PlacesTimeZones.cityName(model.timezone)))
                            .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        OnboardLink(title: L("Change"), action: pickZone)
                            .accessibilityLabel(L("Change the time zone"))
                    }
                    if let error = form.error("timezone") { FieldError(error) }
                }
                .padding(.horizontal, 4)
                .id("timezone")
            }
        } trailing: {
            FormBlock(question: .when, title: L("Opening hours")) {
                FormChoices(options: presets, selection: Binding(get: { model.weekPreset }, set: { preset in
                    guard let preset else { return }
                    model.week = OnboardSetupModel.preset(preset)
                    form.clear("hours")
                }))
                week
            }
        }
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("Your week")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Spacer(minLength: 8)
                OnboardLink(title: model.editingHours ? L("Done editing") : L("Edit hours")) {
                    withAnimation(.easeOut(duration: 0.2)) { model.editingHours.toggle() }
                }
            }
            if model.editingHours {
                TeamWeekEditor(schedule: Binding(get: { model.week }, set: { model.week = $0; form.clear("hours") }), closedHint: L("Closed: no visits that day."))
            } else {
                ForEach(Array(TeamHours.summary(model.week).enumerated()), id: \.offset) { _, run in
                    HStack(alignment: .firstTextBaseline) {
                        Text(run.days).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        Spacer(minLength: 12)
                        Text(run.hours).font(Theme.text(14)).foregroundStyle(run.open ? Theme.inkStrong : Theme.inkSoft).multilineTextAlignment(.trailing)
                    }
                }
            }
            if let error = form.error("hours") { FieldError(error) }
        }
        .padding(.horizontal, 12)
        .padding(.top, 2)
        .padding(.bottom, 12)
        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(form.error("hours") != nil ? Theme.destructive : .clear, lineWidth: Theme.borderWidth))
        .id("hours")
    }
}

// MARK: - Spaces

struct OnboardSpacesPage: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    /// The adder at work ("groomer", "stay").
    @State private var working: String?

    private var areas: [String] { model.placeAreas }

    var body: some View {
        if model.spacesFailed {
            ErrorState(message: L("We couldn’t read your spaces.")) { await model.loadSpaces() }
        } else if areas.isEmpty && !model.hasVisits {
            // Only stays: nothing else to put beside them but booking.
            OnboardColumns { stays } trailing: { online }
        } else {
            OnboardColumns {
                visits
                if model.offersStays { stays }
            } trailing: {
                online
            }
        }
    }

    @ViewBuilder private var visits: some View {
        if areas.isEmpty {
            FormBlock(hue: .mint, title: L("Your visits"), systemImage: "paw-print") { atOnce }
        } else {
            let words = OnboardSetupModel.spaceWords(areas)
            FormBlock(question: .where, title: words.question, systemImage: "door-open") {
                FormChoices(options: [
                    OptionCard("no", title: words.one, icon: "square", hue: .mint),
                    OptionCard("yes", title: words.many, icon: "layout-grid", hue: .sky),
                ], selection: Binding<String?>(get: { model.usesRooms.nonEmpty }, set: { model.usesRooms = $0 ?? ""; form.clear("rooms") }), invalid: form.error("rooms") != nil, minimum: 200)
                .id("rooms")
                if let error = form.error("rooms") { FieldError(error) }
                if model.usesRooms == "no" { atOnce }
                if model.usesRooms == "yes" {
                    list(model.activeRooms.map { ($0.id, $0.name, $0.capacity ?? 1) }, icon: "door-open", many: "%d at a time", one: "1 at a time")
                    ForEach(areas, id: \.self) { area in
                        let words = Self.roomWords(area)
                        adder(area, heading: areas.count > 1 ? model.categoryName(area) : nil, prompt: words.placeholder, add: words.add) { try await model.addRoom(area) }
                    }
                }
            }
        }
    }

    private var atOnce: some View {
        FormStepper(L("How many pets at once?"), value: $model.capacity, in: 1...10, icon: "paw-print", hue: .mint,
                    hint: L("Drying one dog while bathing another is 2."))
    }

    // MARK: What there is, and adding another

    @ViewBuilder private func list(_ spaces: [(id: String, name: String, capacity: Int)], icon: String, many: String, one: String) -> some View {
        if !spaces.isEmpty {
            VStack(spacing: 6) {
                ForEach(spaces, id: \.id) { space in
                    HStack(spacing: 10) {
                        Glyph(icon, size: 16).foregroundStyle(Theme.blue)
                        Text(space.name).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        Spacer(minLength: 8)
                        Text(LP(space.capacity, one, many)).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                }
            }
        }
    }

    private func adder(_ key: String, heading: String?, prompt: String, add: String, action: @escaping () async throws -> Void) -> some View {
        let name = Binding(get: { model.adding[key]?.name ?? "" }, set: { model.adding[key, default: .init()].name = $0 })
        let capacity = Binding(get: { model.adding[key]?.capacity ?? 1 }, set: { model.adding[key, default: .init()].capacity = $0 })
        let empty = name.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty
        let save = {
            guard !empty, working == nil else { return }
            working = key
            Task {
                defer { working = nil }
                do {
                    try await action()
                    form.clear("rooms")
                    form.clear("stays")
                } catch {
                    Toast.error(errorText(error, fallback: L("Could not add the room.")))
                }
            }
        }
        return VStack(alignment: .leading, spacing: 12) {
            if let heading { Text(heading).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong) }
            // The keyboard covers the button: its own key adds the space too.
            PMTextField(L("Name"), text: name, prompt: prompt, capitalization: .words)
                .submitLabel(.done)
                .onSubmit(save)
            FormStepper(L("How many pets at once?"), value: capacity, in: 1...(key == OnboardSetupModel.staySpace ? 200 : 10), icon: nil)
            PMButton(add, systemImage: "plus", variant: .outline, size: .modal, fullWidth: true, isWorking: working == key, action: save)
                .disabled(empty || working != nil)
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4])))
    }

    private static func roomWords(_ category: String) -> (placeholder: String, add: String) {
        switch category {
        case "vet", "emergency": (L("e.g. Consult room 1"), L("Add consult room"))
        case "groomer": (L("e.g. Table 1"), L("Add table or tub"))
        case "trainer": (L("e.g. Main room"), L("Add class room"))
        default: (L("e.g. Room 1"), L("Add room"))
        }
    }

    // MARK: Stays (web setup/stay-setup.tsx)

    @ViewBuilder private var stays: some View {
        FormBlock(hue: .lavender, title: L("Stays"), systemImage: "bed-double") {
            if model.offersBoarding {
                HStack(alignment: .top, spacing: 12) {
                    TimeField(label: L("Check-in from"), value: $model.checkIn, from: "00:00", to: "23:45", key: "checkIn", form: form)
                    TimeField(label: L("Check-out by"), value: $model.checkOut, from: "00:00", to: "23:45", key: "checkOut", form: form)
                }
            }
            if model.offersDaycare {
                HStack(alignment: .top, spacing: 12) {
                    TimeField(label: L("Daycare from"), value: $model.daycareStart, from: "00:00", to: "23:45", key: "daycareStart", form: form)
                    TimeField(label: L("Pickup by"), value: $model.daycareEnd, from: "00:00", to: "23:45", key: "daycareEnd", form: form)
                }
            }
        }
        FormBlock(hue: .lavender, title: L("Where do the pets stay?"), systemImage: "house") {
            // Several already: they are listed, there is nothing to choose.
            if model.activeUnits.count < 2 {
                FormChoices(options: [
                    OptionCard(OnboardSetupModel.StayPlace.one, title: L("One place"), description: L("Your home, a room or an area."), icon: "house", hue: .lavender),
                    OptionCard(OnboardSetupModel.StayPlace.many, title: L("Several spaces"), description: L("Kennels, suites or rooms, each with its own room for pets."), icon: "layout-grid", hue: .sky),
                ], selection: $model.stayPlace)
            }
            if !model.severalPlaces {
                FormStepper(L("How many pets fit at once?"), value: $model.stayCapacity, in: 1...200, icon: "paw-print", hue: .lavender)
            } else {
                list(model.activeUnits.map { ($0.id, $0.name ?? "", $0.capacity ?? 1) }, icon: "bed-double", many: "%d pets", one: "1 pet")
                adder(OnboardSetupModel.staySpace, heading: nil, prompt: L("e.g. Suite 1"), add: L("Add a space")) { try await model.addStaySpace() }
            }
            if let error = form.error("stays") { FieldError(error) }
        }
        .id("stays")
    }

    // MARK: Online booking (web `OnlineBookingFields`)

    private var online: some View {
        FormBlock(question: .when, title: L("Online booking"), systemImage: "calendar-check") {
            ToggleRow(title: L("Families can book online"), subtitle: L("Only families linked to you, inside your hours."), isOn: $model.allowOnline)
            if model.allowOnline {
                FormChoices(options: [
                    OptionCard("approve", title: L("I confirm each booking"), description: L("The time is held until you answer."), icon: "hand", hue: .butter),
                    OptionCard("instant", title: L("They confirm themselves"), description: L("It goes straight into the Schedule."), icon: "zap", hue: .mint),
                ], selection: $model.confirmMode)
            }
        }
    }
}
