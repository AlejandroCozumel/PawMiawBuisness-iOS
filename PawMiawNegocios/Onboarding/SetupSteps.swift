//
//  SetupSteps.swift
//  PawMiawNegocios
//
//  Setup's last two steps: the main location (address, the time zone as an
//  explicit choice, the week from a preset, the time between visits; web
//  setup/location-step.tsx) and how you work (rooms or how many pets at once,
//  the stays' times and space, online booking; web setup/work-step.tsx).
//

import SwiftUI

// MARK: - Step 4: the main location

struct OnboardLocationStep: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    let pickZone: () -> Void

    private var presets: [OptionCard<OnboardSetupModel.WeekPreset>] {
        [
            OptionCard(.weekdays, title: L("Office hours"), description: L("Monday to Friday, 9:00 to 17:00"), icon: "briefcase-business", accent: Theme.aqua),
            OptionCard(.split, title: L("With a lunch break"), description: L("Mon–Fri 9–14 and 16–20, Saturday 10–14"), icon: "coffee", accent: Theme.mango),
            OptionCard(.everyDay, title: L("Every day"), description: L("Monday to Sunday, 9:00 to 18:00"), icon: "calendar-days", accent: Theme.lime),
        ]
    }

    var body: some View {
        OnboardBlock(icon: "map-pin", accent: Theme.pink, title: L("Location details")) {
            PMTextField(L("Address or service area"), text: $model.address, key: "address", form: form, prompt: L("e.g. Av. Juárez 10, Centro, CDMX"),
                        hint: L("If you only visit homes, the neighborhoods you cover."), capitalization: .words, required: true)
            FormField(label: L("Time zone"), key: "timezone", hint: zoneHint, form: form, required: true) {
                Button(action: pickZone) {
                    HStack {
                        Text(model.timezone.isEmpty ? L("Choose the time zone") : TeamHours.zoneLabel(model.timezone))
                            .foregroundStyle(model.timezone.isEmpty ? Theme.inkSoft : Theme.inkStrong)
                        Spacer()
                        Glyph("chevrons-up-down", size: 16).foregroundStyle(Theme.inkSoft)
                    }
                    .fieldChrome(invalid: form.error("timezone") != nil)
                }
                .buttonStyle(.plain)
            }
        }
        OnboardBlock(icon: "calendar-days", accent: Theme.lime, title: L("Opening hours"), required: true, hint: L("Start with a schedule, then adjust any day.")) {
            OptionCards(options: presets, selection: Binding(get: { model.weekPreset }, set: { preset in
                guard let preset else { return }
                model.week = OnboardSetupModel.preset(preset)
                form.clear("hours")
            }))
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 8) {
                        Glyph("clock-3", size: 16).foregroundStyle(Theme.blue)
                        Text(L("Your weekly schedule")).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    }
                    Spacer()
                    PMButton(model.editingHours ? L("Done editing") : L("Edit hours"), variant: .link, size: .slim) {
                        withAnimation(.easeOut(duration: 0.2)) { model.editingHours.toggle() }
                    }
                }
                if model.editingHours {
                    TeamWeekEditor(schedule: Binding(get: { model.week }, set: { model.week = $0; form.clear("hours") }), closedHint: L("Closed: no visits that day."))
                } else {
                    ForEach(Array(TeamHours.summary(model.week).enumerated()), id: \.offset) { _, run in
                        HStack {
                            Text(run.days).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.inkStrong)
                            Spacer()
                            Text(run.hours).font(Theme.text(14)).foregroundStyle(run.open ? Theme.inkStrong : Theme.inkSoft).multilineTextAlignment(.trailing)
                        }
                    }
                }
                if let error = form.error("hours") {
                    Text(error).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.coral)
                }
            }
            .padding(12)
            .background(Theme.wash(Theme.surfaceMuted, 40), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(form.error("hours") != nil ? Theme.coral : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .id("hours")
            Text(L("Days you close (holidays, vacations) are added later in Availability.")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
        }
        OnboardBlock(icon: "calendar-clock", accent: Theme.pink, title: L("Visits")) {
            MenuField(label: L("Time between visits"), options: TeamHours.withSaved(TeamHours.bufferOptions, model.buffer).map { ($0, TeamHours.duration($0)) }, selection: $model.buffer)
            Text(L("Kept free after each visit to clean up. Double bookings and free times online count it.")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
        }
        .disabled(model.saving)
    }

    private var zoneHint: String {
        let confirmed = model.state?.location?.timezoneConfirmed == true
        if !confirmed, !model.timezone.isEmpty, model.timezone == model.suggestedZone {
            return TimeZone.current.identifier == model.timezone
                ? L("Using your device’s time zone. You can change it for this location.")
                : L("Suggested from your country and this device’s clock. Change it if this location keeps another time.")
        }
        return L("Bookings and reminders follow this time zone.")
    }
}

// MARK: - Step 5: how you work

struct OnboardWorkStep: View {
    @ObservedObject var model: OnboardSetupModel
    @ObservedObject var form: FormState
    @State private var roomNames: [String: String] = [:]
    @State private var roomCapacities: [String: Int] = [:]
    @State private var adding: String?

    var body: some View {
        let areas = model.placeAreas
        let words = OnboardSetupModel.spaceWords(areas)
        let stays = model.offersBoarding || model.offersDaycare
        if !areas.isEmpty {
            OnboardBlock(icon: "door-open", accent: Theme.lime, title: words.question, required: true,
                         hint: [words.meaning, words.why, stays ? L("Rooms for stays go below, on their own.") : nil].compactMap { $0 }.joined(separator: " ")) {
                ChoiceCards(options: [
                    ("no", words.one, L("Nothing to keep track of: we only ask how many pets you see at once.")),
                    ("yes", words.many, L("Each visit takes one; we warn before two share it.")),
                ], selection: Binding(get: { model.usesRooms }, set: { model.usesRooms = $0; form.clear("rooms") }))
                .id("rooms")
                if model.usesRooms == "yes" {
                    roomsEditor(areas)
                } else if model.usesRooms == "no" {
                    capacityRow
                }
                if let error = form.error("rooms") {
                    Text(error).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.coral)
                }
            }
        } else if model.hasVisits {
            OnboardBlock(icon: "paw-print", accent: Theme.lime, title: L("Your visits")) { capacityRow }
        }
        if stays { staysBlock }
        onlineBlock
    }

    private var capacityRow: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(L("How many pets do you take at once?")).font(Theme.text(16, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    Text("*").font(.brandText(14, weight: .bold)).foregroundStyle(Theme.coral)
                }
                Text(L("A groomer drying one dog while bathing another takes 2. People who join your team start with the same."))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            OnboardCountStepper(value: $model.capacity, label: L("How many pets do you take at once?"))
        }
        .padding(12)
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
    }

    // MARK: Rooms (web setup/rooms-setup.tsx)

    @ViewBuilder
    private func roomsEditor(_ areas: [String]) -> some View {
        if !model.activeRooms.isEmpty {
            VStack(spacing: 6) {
                ForEach(model.activeRooms) { room in
                    HStack(spacing: 8) {
                        Glyph("door-open", size: 16).foregroundStyle(Theme.blue)
                        Text(room.name).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        Spacer()
                        Text(LP(room.capacity ?? 1, "1 at a time", "%d at a time")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                }
            }
        }
        ForEach(areas, id: \.self) { area in
            roomAdder(area, showsHeading: areas.count > 1)
        }
    }

    private func roomAdder(_ area: String, showsHeading: Bool) -> some View {
        let words = Self.roomWords(area)
        let name = Binding(get: { roomNames[area] ?? "" }, set: { roomNames[area] = $0 })
        let capacity = Binding(get: { roomCapacities[area] ?? 1 }, set: { roomCapacities[area] = $0 })
        return VStack(alignment: .leading, spacing: 10) {
            if showsHeading {
                Text(model.catalog?.categories?.first { $0.id == area }?.label ?? area)
                    .font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
            }
            PMTextField(L("Name"), text: name, prompt: words.placeholder, capitalization: .words)
            HStack {
                Text(L("Pets at once")).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.inkStrong)
                Spacer()
                OnboardCountStepper(value: capacity, label: L("Pets at once"))
            }
            PMButton(words.add, systemImage: "plus", variant: .outline, size: .compact, isWorking: adding == area) {
                let typed = name.wrappedValue.trimmingCharacters(in: .whitespaces)
                guard !typed.isEmpty else { Toast.error(L("Give the room a name.")); return }
                adding = area
                Task {
                    if await model.addRoom(category: area, name: typed, capacity: capacity.wrappedValue) {
                        roomNames[area] = ""
                        roomCapacities[area] = 1
                        form.clear("rooms")
                    }
                    adding = nil
                }
            }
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

    private var staysBlock: some View {
        OnboardBlock(icon: "bed-double", accent: Theme.lavender, title: L("Stays"), required: true,
                     hint: L("Times and capacity tell families when to come and keep two from booking the last place. Rates can wait.")) {
            if model.offersBoarding {
                Text(L("Boarding")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                HStack(alignment: .top, spacing: 12) {
                    TimeField(label: L("Check-in from"), value: $model.checkIn, from: "00:00", to: "23:45", key: "checkIn", form: form, required: true)
                    TimeField(label: L("Check-out by"), value: $model.checkOut, from: "00:00", to: "23:45", key: "checkOut", form: form, required: true)
                }
            }
            if model.offersDaycare {
                Text(L("Daycare")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                HStack(alignment: .top, spacing: 12) {
                    TimeField(label: L("Arrival from"), value: $model.daycareStart, from: "00:00", to: "23:45", key: "daycareStart", form: form, required: true)
                    TimeField(label: L("Pickup by"), value: $model.daycareEnd, from: "00:00", to: "23:45", key: "daycareEnd", form: form, required: true)
                }
            }
            FormField(label: L("Where do the pets stay?"), key: "stayPlace", form: form, required: true) {
                if model.stayPlace == .many {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("Your stay units")).font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        ForEach(model.activeUnits) { unit in
                            HStack {
                                Text(unit.name ?? "").font(Theme.text(14)).foregroundStyle(Theme.inkStrong)
                                Spacer()
                                Text(LP(unit.capacity ?? 1, "1 pet", "%d pets")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                            }
                        }
                        Text(L("Add or change them later in Stays.")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                    }
                } else {
                    ChoiceCards(options: [("one", L("One place"), L("Your home, a room or an area: just say how many pets fit."))],
                                selection: Binding(get: { model.stayPlace == .one ? "one" : "" }, set: { _ in model.stayPlace = .one; form.clear("stayPlace") }))
                }
            }
            if model.stayPlace == .one {
                HStack {
                    Text(L("How many pets fit at once?")).font(Theme.text(14, weight: .medium)).foregroundStyle(Theme.inkStrong)
                    Spacer()
                    OnboardCountStepper(value: $model.stayCapacity, range: 1...200, label: L("How many pets fit at once?"))
                }
                Text(L("Several kennels or suites, each with its own capacity, are added later in Stays.")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
            }
        }
        .disabled(model.saving)
    }

    // MARK: Online booking (web work-step.tsx `OnlineBookingFields`)

    private var onlineBlock: some View {
        OnboardBlock(icon: "calendar-check", accent: Theme.aqua, title: L("Can families book online?")) {
            ToggleRow(title: L("Families can ask for visits online"),
                      subtitle: L("Only families already linked to you can book, from the PawMiaw app, inside your hours."),
                      isOn: $model.allowOnline)
            if model.allowOnline {
                VStack(alignment: .leading, spacing: 12) {
                    Text(L("How bookings are confirmed")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    ChoiceCards(options: [
                        ("approve", L("I confirm each booking"), L("The time is held while you answer: confirm it, move it or decline it. With no answer it is released.")),
                        ("instant", L("They confirm themselves"), L("A booking goes straight into the Schedule, like one your team made.")),
                    ], selection: $model.confirmMode)
                    MenuField(label: L("Minimum notice"), options: TeamHours.withSaved(TeamHours.noticeOptions, model.notice).map { ($0, TeamHours.notice($0)) }, selection: $model.notice)
                    MenuField(label: L("How far ahead"),
                              options: [(-1, TeamHours.horizon(nil))] + (model.horizon.map { TeamHours.withSaved(TeamHours.horizonOptions, $0) } ?? TeamHours.horizonOptions).map { ($0, TeamHours.horizon($0)) },
                              selection: Binding(get: { model.horizon ?? -1 }, set: { model.horizon = $0 < 0 ? nil : $0 }))
                }
            }
        }
        .disabled(model.saving)
    }
}
