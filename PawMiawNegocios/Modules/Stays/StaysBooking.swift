//
//  StaysBooking.swift
//  PawMiawNegocios
//
//  A new stay in three steps (web stay-booking-sheet.tsx): who (the client
//  and pets), when and where (boarding or daycare, the days, the times and a
//  room that fits: species, capacity, full nights), then the price and how to
//  save it — booked now, or held as a request — with the owner's words and a
//  note for the team. Who: the shared ClientPetPicker.
//

import SwiftUI

private enum StaysBookingStep: Int, CaseIterable { case who, when, confirm }

struct StaysBookingSheet: View {
    let preset: StaysBookingPreset
    let onBooked: () -> Void

    @EnvironmentObject private var workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = FormState()
    @State private var step: StaysBookingStep = .who
    @State private var kind = "boarding"
    @State private var client: PickedClient?
    @State private var petIds: [String] = []
    @State private var checkInDay = ""
    @State private var checkOutDay = ""
    @State private var checkInTime = "14:00"
    @State private var checkOutTime = "11:00"
    @State private var unitId: String?
    @State private var rate: Int?
    @State private var rateTouched = false
    @State private var asRequest = false
    @State private var ownerInstructions = ""
    @State private var internalNotes = ""
    @State private var settings: StaysSettings?
    @State private var units: [StaysUnit] = []
    @State private var rangeStays: [StaysStay] = []
    @State private var working = false

    private var effectiveCheckOut: String { kind == "daycare" ? checkInDay : checkOutDay }
    private var datesReady: Bool { !checkInDay.isEmpty && (kind == "daycare" || (!checkOutDay.isEmpty && checkOutDay > checkInDay)) }
    private var pets: [PickedPet] { client?.activePets.filter { petIds.contains($0.id) } ?? [] }
    private var petCount: Int { max(1, pets.count) }
    private var nights: Int { StaysDay.nights(kind: kind, from: checkInDay, to: effectiveCheckOut) }
    private var currency: String { settings?.currency ?? workspace.currency }

    private struct RoomOption: Identifiable {
        let unit: StaysUnit
        let detail: String
        let available: Bool
        var id: String { unit.id }
    }

    private var roomOptions: [RoomOption] {
        units.map { unit in
            let dayRoom = !StaysDay.roomTakes(unitKind: unit.unitKind, stayKind: kind)
            let wrongSpecies = pets.contains { unit.species != "any" && ($0.petSpecies ?? "").lowercased() != unit.species }
            let tooSmall = pets.count > unit.seats
            let fullOn = datesReady ? StaysDay.firstFullDay(capacity: unit.seats, stays: rangeStays, unitId: unit.id, kind: kind, from: checkInDay, to: effectiveCheckOut, pets: petCount) : nil
            let unitRate = kind == "daycare" ? unit.dayRateCents : unit.nightlyRateCents
            let detail = dayRoom ? L("Daycare only")
                : wrongSpecies ? L("Not for this species")
                : tooSmall ? LF("Holds %d", unit.seats)
                : fullOn.map { LF("Full on %@", StaysDay.short($0)) }
                ?? "\(StaysWords.unitKind(unit.kind)) · \((unitRate ?? 0) > 0 ? Money.format(unitRate, currency: currency) : L("No rate set"))"
            return RoomOption(unit: unit, detail: detail, available: !dayRoom && !wrongSpecies && !tooSmall && fullOn == nil)
        }
    }

    var body: some View {
        ProviderModal(title: L("New stay"), subtitle: L("Book boarding or a day of daycare. The room is held as soon as you save."),
                      systemImage: "bed-double", accent: .aqua, isDirty: client != nil || step != .who, form: form,
                      primaryTitle: step == .confirm ? (asRequest ? L("Save request") : L("Book stay")) : L("Continue"),
                      isWorking: working,
                      steps: ModalSteps(steps: [(L("Who"), "user-round"), (L("When and where"), "calendar-days"), (L("Confirm"), "check")], current: step.rawValue),
                      onBack: step != .who ? { step = StaysBookingStep(rawValue: step.rawValue - 1) ?? .who } : nil,
                      primaryIcon: step == .confirm ? "check" : nil,
                      onPrimary: next) {
            if step != .who, let client {
                // What it's about, once chosen — the same pills as the other create modals; Back changes it.
                ContextPills(client: client.ownerName, linked: client.householdId != nil, pets: pets.map(\.name)) {
                    if step == .confirm {
                        Chip(text: "\(StaysWords.kind(kind)) · \(kind == "daycare" ? StaysDay.short(checkInDay) : "\(StaysDay.short(checkInDay)) – \(StaysDay.short(effectiveCheckOut))")",
                             tone: .muted, icon: kind == "daycare" ? "sun" : "moon", size: .large)
                        if let room = units.first(where: { $0.id == unitId }) { Chip(text: room.name, tone: .muted, icon: "bed-double", size: .large) }
                    }
                }
            }
            switch step {
            case .who:
                ClientPetPicker(client: $client, petIds: $petIds, pets: .several, petRequired: true, petKey: "pets", form: form)
            case .when:
                whenStep
            case .confirm:
                confirmStep
            }
        }
        .task { await loadBasics() }
        .onChange(of: kind) { _, _ in applyDefaultTimes(); clearRoomIfUnfit() }
        .task(id: [checkInDay, effectiveCheckOut, workspace.locationId ?? ""]) {
            await loadRange()
        }
        .onChange(of: unitId) { _, _ in applyRoomRate() }
    }

    // MARK: Steps

    @ViewBuilder
    private var whenStep: some View {
        FormFlow {
            FormBlock(question: .what, title: L("What"), hint: L("Nights, or just the day."), systemImage: "paw-print") {
                FormChoices(options: [OptionCard("boarding", title: L("Boarding"), description: L("Sleeps here"), icon: "moon", hue: .periwinkle),
                                      OptionCard("daycare", title: L("Daycare"), description: L("Goes home the same day"), icon: "sun", hue: .butter)],
                            selection: $kind)
            }
            FormBlock(question: .when, title: L("When"), hint: L("Days and times.")) {
                // A new stay starts today or later (the server says the same).
                DateRangeField(start: $checkInDay, end: $checkOutDay, startLabel: kind == "daycare" ? L("Day") : L("Check-in"), endLabel: L("Check-out"),
                               lengthLabel: { StaysWords.units(kind, $0) }, single: kind == "daycare", min: StaysDay.today(), key: "dates", form: form)
                FormGrid {
                    TimeField(label: L("Arrival time"), value: $checkInTime, icon: "log-in")
                    TimeField(label: L("Pickup time"), value: $checkOutTime, icon: "log-out")
                }
            }
            FormBlock(question: .where, title: L("Room"), hint: units.isEmpty ? L("Add rooms in the Rooms tab to assign them here.") : L("Only rooms that fit can be chosen."),
                      systemImage: "door-open") {
                // A room that doesn't fit says why and can't be chosen.
                FormChoices(options: [OptionCard<String?>(nil, title: L("Decide later"), description: L("Book now, assign a room before arrival"), icon: "clock-3", hue: .grey)]
                                + roomOptions.map { option in
                                    OptionCard<String?>(option.unit.id, title: option.unit.name,
                                                        description: option.available ? option.detail : StaysWords.unitKind(option.unit.kind),
                                                        icon: Self.unitIcon(option.unit.unitKind), unavailableReason: option.available ? nil : option.detail,
                                                        hue: Self.unitHue(option.unit.unitKind))
                                },
                            selection: $unitId)
            }
        }
    }

    /// A room kind's look (web `UNIT_LOOK`).
    private static func unitIcon(_ kind: String) -> String {
        switch kind {
        case "suite": "crown"
        case "condo": "cat"
        case "run": "fence"
        case "playroom": "blocks"
        default: "house"
        }
    }

    private static func unitHue(_ kind: String) -> Hue {
        switch kind {
        case "suite": .lavender
        case "condo": .peach
        case "run": .mint
        case "playroom": .butter
        default: .sky
        }
    }

    @ViewBuilder
    private var confirmStep: some View {
        let zeroTyped = rate != nil && (rate ?? 0) <= 0
        FormFlow {
            FormBlock(question: .price, title: L("Price"), systemImage: "tag") {
                FormGrid {
                    MoneyField(label: kind == "daycare" ? L("Price per pet per day") : L("Price per pet per night"), cents: Binding(get: { rate }, set: { rate = $0; rateTouched = true }), key: "rate", form: form)
                        .id("rate-\(unitId ?? "none")-\(kind)")
                    // The total, as tall as the price beside it.
                    HStack {
                        Text(StaysWords.units(kind, nights) + (petCount > 1 ? " × " + LF("%d pets", petCount) : "")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                        Spacer()
                        Text(rate == nil || zeroTyped ? L("No price yet") : Money.format(nights * (rate ?? 0) * petCount, currency: currency)).font(.brandHeading(20)).foregroundStyle(Theme.inkStrong)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 68)
                    .background(Theme.wash(FormQuestion.price.hue.color, 20), in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                }
                if zeroTyped {
                    Text(L("A price is more than $0. To not charge it, leave it empty and give it as a courtesy when charging.")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.destructive)
                } else if rate == nil {
                    // Booking only holds the room: the bill at check-out is where it gets its price, or goes as a courtesy.
                    FormNotice(tone: .warn, message: L("No price yet: when charging the check-out, you put one or give it as a courtesy."), icon: "tag")
                }
            }
            FormBlock(question: .save, title: L("How to save it")) {
                FormChoices(options: [OptionCard(false, title: L("Book now"), description: L("Confirmed, and the room is held."), icon: "check", hue: .mint),
                                      OptionCard(true, title: L("Hold as a request"), description: L("Keeps the room, confirm it later"), icon: "clock-3", hue: .peach)],
                            selection: $asRequest)
            }
            FormBlock(question: .notes, title: L("Notes")) {
                PMTextField(L("What the owner asked for"), text: $ownerInstructions, prompt: L("e.g. Afraid of thunder, no chicken treats"), multiline: true, icon: "paw-print")
                PMTextField(L("Note for the team"), text: $internalNotes, prompt: L("Only your team sees this"), multiline: true, icon: "notebook-pen")
            }
        }
    }

    // MARK: Work

    private func loadBasics() async {
        if checkInDay.isEmpty {
            checkInDay = preset.day < StaysDay.today() ? StaysDay.today() : preset.day
            checkOutDay = StaysDay.add(checkInDay, 1)
            unitId = preset.unitId
        }
        async let settingsCall: StaysSettings? = try? await API.get("/provider-stays/settings")
        async let unitsCall: [StaysUnit]? = try? await API.get("/provider-stays/units", query: ["locationId": workspace.locationId])
        settings = await settingsCall
        units = (await unitsCall) ?? []
        applyDefaultTimes()
        // The dates may have loaded first, with no rooms to check yet.
        clearRoomIfUnfit()
        applyRoomRate()
    }

    private func loadRange() async {
        guard datesReady else { return }
        let from = checkInDay
        let to = effectiveCheckOut
        let location = workspace.locationId
        let page: StaysPage? = try? await API.get("/provider-stays", query: ["from": from, "to": to, "locationId": location])
        guard !Task.isCancelled, from == checkInDay, to == effectiveCheckOut, location == workspace.locationId else { return }
        rangeStays = page?.items ?? []
        clearRoomIfUnfit()
    }

    private func applyDefaultTimes() {
        guard let settings else { return }
        checkInTime = (kind == "daycare" ? settings.daycareStartTime : settings.checkInTime) ?? checkInTime
        checkOutTime = (kind == "daycare" ? settings.daycareEndTime : settings.checkOutTime) ?? checkOutTime
    }

    /// A room that stopped fitting (other pets, other dates) is let go.
    private func clearRoomIfUnfit() {
        if let unitId, roomOptions.contains(where: { $0.unit.id == unitId && !$0.available }) { self.unitId = nil }
    }

    private func applyRoomRate() {
        guard !rateTouched else { return }
        guard let room = units.first(where: { $0.id == unitId }) else { rate = nil; return }
        let cents = kind == "daycare" ? room.dayRateCents : room.nightlyRateCents
        rate = (cents ?? 0) > 0 ? cents : nil
    }

    private func next() {
        switch step {
        case .who:
            guard form.check([
                ("client", client == nil ? L("Choose the client first.") : nil),
                ("pets", client != nil && petIds.isEmpty ? L("Choose at least one pet.") : nil),
            ]) else { return }
            step = .when
        case .when:
            guard form.check([("dates", datesReady ? nil : (kind == "daycare" ? L("Choose a day") : L("Check-out has to be after check-in.")))]) else { return }
            step = .confirm
        case .confirm:
            book()
        }
    }

    private func book() {
        guard let client else { return }
        guard form.check([("rate", rate != nil && (rate ?? 0) <= 0 ? L("A price is more than $0. To not charge it, leave it empty and give it as a courtesy when charging.") : nil)]) else { return }
        working = true
        Task {
            defer { working = false }
            var body: [String: Any?] = [
                "providerClientId": client.id,
                "providerClientPetIds": petIds,
                "kind": kind,
                "status": asRequest ? "requested" : "confirmed",
                "unitId": unitId,
                "checkInDay": checkInDay,
                "checkInTime": checkInTime,
                "checkOutDay": effectiveCheckOut,
                "checkOutTime": checkOutTime,
                "rateCents": (rate ?? 0) > 0 ? rate : nil,
                "ownerInstructions": ownerInstructions.nonEmpty,
                "internalNotes": internalNotes.nonEmpty,
            ]
            // One location: none to choose, so the key is left out (in the literal it would go as null).
            if let locationId = workspace.locationId { body["locationId"] = locationId }
            do {
                let stay: StaysStay = try await API.post("/provider-stays", body: body)
                let range = kind == "daycare" ? StaysDay.short(checkInDay) : "\(StaysDay.short(checkInDay)) – \(StaysDay.short(effectiveCheckOut))"
                Toast.show(LF("%@ booked · %@", stay.petNames, range))
                announceDataChanged()
                onBooked()
                dismiss()
            } catch {
                Toast.error(error, fallback: L("Could not book this stay."))
            }
        }
    }
}
