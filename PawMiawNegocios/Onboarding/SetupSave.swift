//
//  SetupSave.swift
//  PawMiawNegocios
//
//  What each setup step checks and saves (the web's `next()` in setup/*-step.tsx).
//  Every save answers the whole setup state, which the next step opens from.
//

import SwiftUI

extension OnboardSetupModel {
    /// Next on the current step. Returns true when setup is finished.
    func next(form: FormState) async -> Bool {
        switch step {
        case .region: await saveRegion(form: form)
        case .business: pane == .details ? await saveDetails(form: form) : await saveServices(form: form)
        case .location: await saveLocation(form: form)
        case .work: return await saveWork(form: form)
        }
        return false
    }

    /// Back: the business step's services go back to its details; otherwise the step before,
    /// landing on its end (the services, for the business).
    func back() async {
        if step == .business, pane == .services { pane = .details; return }
        guard let index = OnboardStep.allCases.firstIndex(of: step), index > 0 else { return }
        let previous = OnboardStep.allCases[index - 1]
        await enter(previous, servicesPane: previous == .business)
    }

    private func saved(_ fresh: OnboardSetupState) { state = fresh }

    // MARK: Country and money → PUT /provider-setup/region

    private func saveRegion(form: FormState) async {
        guard state?.canEditRegion != false else { return }
        guard form.check([
            ("country", country.isEmpty ? L("Choose a country from the list.") : nil),
            ("tax", taxBps == nil ? L("Enter the tax rate as a percentage, like 16.") : nil),
        ]), let bps = taxBps else { return }
        saving = true
        defer { saving = false }
        do {
            let fresh: OnboardSetupState = try await API.put("/provider-setup/region", body: [
                "country": country, "currency": currency, "defaultTaxRateBps": bps, "pricesIncludeTax": included,
                "clientLanguage": language, "cashDifferenceAlertAmount": cashAlert,
            ])
            saved(fresh)
            await Workspace.shared.refresh()
            await enter(.business)
        } catch {
            form.apply(error, known: ["country": "country", "currency": "currency", "defaultTaxRateBps": "tax", "cashDifferenceAlertAmount": "cash"])
        }
    }

    // MARK: The business → PATCH /users/me, the logo, PUT /provider-setup/business/details

    private static func phoneProblem(_ value: String, international: Bool) -> String? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return nil }
        let digits = trimmed.filter(\.isNumber).count
        if digits < 8 || digits > 15 { return L("Finish the phone number, or leave it empty.") }
        if international && !trimmed.hasPrefix("+") { return L("Start with + and the country code, like +52 55 1234 5678.") }
        return nil
    }

    private func saveDetails(form: FormState) async {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = phone.trimmingCharacters(in: .whitespaces)
        let emailOk = cleanEmail.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, options: .regularExpression) != nil
        guard form.check([
            ("personName", person != nil && personName.trimmingCharacters(in: .whitespaces).isEmpty ? L("Add your name.") : nil),
            ("personPhone", person != nil ? Self.phoneProblem(personPhone, international: false) : nil),
            ("name", cleanName.isEmpty ? L("Your business needs a name.") : nil),
            ("email", cleanEmail.isEmpty ? L("Email is required.") : (emailOk ? nil : L("Check the email address."))),
            ("phone", Self.phoneProblem(cleanPhone, international: true)),
            ("categories", categories.isEmpty ? L("Choose at least one thing you offer.") : nil),
        ]) else { return }
        saving = true
        defer { saving = false }
        do {
            if let person {
                let n = personName.trimmingCharacters(in: .whitespaces), p = personPhone.trimmingCharacters(in: .whitespaces)
                if n != (person.name ?? "") || p != (person.phone ?? "") {
                    // An empty phone clears it.
                    self.person = try await API.patch("/users/me", body: ["name": n, "phone": p])
                }
            }
            // The logo is optional: a refused one says so and the step goes on.
            do {
                if let data = logo.data {
                    let _: EmptyResponse = try await ImageUpload.upload(data, to: "/provider-setup/logo", field: "logo")
                } else if logo.removed {
                    try await API.send("DELETE", "/provider-setup/logo")
                }
                logo = PhotoDraft()
            } catch {
                Toast.error(errorText(error, fallback: L("Could not upload the logo.")))
            }
            let fresh: OnboardSetupState = try await API.put("/provider-setup/business/details", body: [
                "name": cleanName, "email": cleanEmail, "phone": cleanPhone.nonEmpty, "enabledCategories": categories,
            ])
            saved(fresh)
            await Workspace.shared.refresh()
            pane = .services
        } catch {
            form.apply(error, known: ["name": "name", "email": "email", "phone": "phone", "enabledCategories": "categories"])
        }
    }

    // MARK: The services → PUT /provider-setup/business

    private func saveServices(form: FormState) async {
        let chosen = chosenServices
        let stayOnlySelected = !categories.isEmpty && categories.allSatisfy { OnboardSetupModel.stayOnly.contains($0) }
        let problem: String? = (chosen.isEmpty && !stayOnlySelected)
            ? L("Tick at least one service you offer.")
            : (categoriesWithoutServices.isEmpty ? nil : L("Each kind of care needs at least one service. Tick one, or go back and switch that kind of care off."))
        guard form.check([("services", problem)]) else { return }
        saving = true
        defer { saving = false }
        do {
            let fresh: OnboardSetupState = try await API.put("/provider-setup/business", body: [
                "name": name.trimmingCharacters(in: .whitespacesAndNewlines),
                "email": email.trimmingCharacters(in: .whitespacesAndNewlines),
                "phone": phone.trimmingCharacters(in: .whitespaces).nonEmpty,
                "enabledCategories": categories,
                "services": chosen,
            ])
            saved(fresh)
            await Workspace.shared.refresh()
            await enter(.location)
        } catch {
            form.apply(error, known: ["services": "services"])
        }
    }

    // MARK: The main location → PUT /provider-setup/location

    private func saveLocation(form: FormState) async {
        let hours: String? = !weekHasOpenDay ? L("Open at least one day.") : (week.allSatisfy(TeamHours.dayIsValid) ? nil : L("Check the opening and closing times."))
        if hours != nil { editingHours = true }
        guard form.check([
            ("address", address.trimmingCharacters(in: .whitespaces).isEmpty ? L("Add the address, or the area you cover.") : nil),
            ("timezone", timezone.isEmpty ? L("Choose the time zone your hours are in.") : nil),
            ("hours", hours),
        ]) else { return }
        let availability = state?.location?.availability
        // Not asked: each service has its own length. Once saved it is changed in Availability.
        let length = (state?.done(.location) == true ? nil : usualVisitLength) ?? availability?.defaultAppointmentDurationMinutes ?? 30
        saving = true
        defer { saving = false }
        do {
            let fresh: OnboardSetupState = try await API.put("/provider-setup/location", body: [
                "address": address.trimmingCharacters(in: .whitespaces),
                "timezone": timezone,
                "weeklySchedule": TeamHours.body(week),
                "defaultAppointmentDurationMinutes": TeamHours.durationOptions.contains(length) ? length : 30,
                "defaultBufferMinutes": TeamHours.bufferOptions.contains(buffer) ? buffer : 0,
            ])
            saved(fresh)
            await Workspace.shared.refresh()
            await enter(.work)
        } catch {
            if let api = error as? APIError, api.code == "invalid_timezone" {
                form.errors = ["timezone": api.message]
                Toast.error(api.message)
            } else if let api = error as? APIError, api.code == "hours_required" {
                form.errors = ["hours": api.message]
                Toast.error(api.message)
            } else {
                form.apply(error, known: ["address": "address", "timezone": "timezone", "weeklySchedule": "hours"])
            }
        }
    }

    // MARK: How you work → rooms, the stay space, PUT /provider-setup/work

    /// Adds a room for an area (POST /provider-rooms), for its offered services only.
    func addRoom(category: String, name: String, capacity: Int) async -> Bool {
        let ids = serviceIds(category)
        guard !ids.isEmpty else { return false }
        do {
            let _: OnboardRoom = try await API.post("/provider-rooms", body: [
                "name": name, "kind": Self.roomKind(category), "capacity": capacity, "serviceIds": ids,
            ])
            await loadRooms()
            return true
        } catch {
            Toast.error(errorText(error, fallback: L("Could not add the room.")))
            return false
        }
    }

    var stayProblems: [(String, String?)] {
        var rules: [(String, String?)] = []
        if offersBoarding {
            rules.append(("checkIn", Self.validClock(checkIn) ? nil : L("Choose a check-in time.")))
            rules.append(("checkOut", Self.validClock(checkOut) ? nil : L("Choose a check-out time.")))
        }
        if offersDaycare {
            rules.append(("daycareStart", Self.validClock(daycareStart) ? nil : L("Choose an arrival time.")))
            let order = Self.validClock(daycareStart) && Self.validClock(daycareEnd) && daycareStart >= daycareEnd
            rules.append(("daycareEnd", !Self.validClock(daycareEnd) ? L("Choose a pickup time.") : (order ? L("Pickup must be after arrival.") : nil)))
        }
        if (offersBoarding || offersDaycare) && stayPlace == .unanswered {
            rules.append(("stayPlace", L("Say where the pets stay.")))
        }
        return rules
    }

    /// "One place": the stays' single space, made or resized before the step so the server finds it.
    private func saveOnePlace() async throws {
        let kind = offersBoarding ? "suite" : "playroom"
        if let existing = activeUnits.first {
            let needsKind = offersBoarding && existing.kind == "playroom"
            guard existing.capacity != stayCapacity || needsKind else { return }
            var values: [String: Any?] = ["capacity": stayCapacity]
            if needsKind { values["kind"] = kind }
            let _: OnboardStayUnit = try await API.patch("/provider-stays/units/\(existing.id)", body: values)
        } else {
            let _: OnboardStayUnit = try await API.post("/provider-stays/units", body: [
                "name": L("Our place"), "kind": kind, "species": "any", "capacity": stayCapacity,
                "nightlyRateCents": 0, "dayRateCents": 0, "notes": nil,
            ])
        }
    }

    private func saveWork(form: FormState) async -> Bool {
        let asks = !placeAreas.isEmpty
        let one = Self.spaceWords(placeAreas).one
        let roomsProblem: String? = !asks ? nil
            : usesRooms.isEmpty ? L("Choose one of the two.")
            : (usesRooms == "yes" && activeRooms.isEmpty ? LF("Add at least one, or choose “%@”.", one) : nil)
        guard form.check([("rooms", roomsProblem)] + stayProblems) else { return false }
        saving = true
        defer { saving = false }
        do {
            if (offersBoarding || offersDaycare) && stayPlace == .one { try await saveOnePlace() }
            var body: [String: Any?] = [
                "usesRooms": usesRooms == "yes",
                "allowOnlineBooking": allowOnline,
                "minBookingNoticeMinutes": notice,
                "bookingHorizonDays": horizon,
                "onlineConfirmMode": confirmMode,
            ]
            if usesRooms != "yes" { body["maxConcurrentVisits"] = min(10, max(1, capacity)) }
            if offersBoarding || offersDaycare {
                var times: [String: Any] = [:]
                if offersBoarding { times["checkInTime"] = checkIn; times["checkOutTime"] = checkOut }
                if offersDaycare { times["daycareStartTime"] = daycareStart; times["daycareEndTime"] = daycareEnd }
                body["stayTimes"] = times
            }
            let fresh: OnboardSetupState = try await API.put("/provider-setup/work", body: body)
            saved(fresh)
            if fresh.setupCompletedAt != nil {
                Toast.show(LF("%@ is ready.", fresh.business?.name ?? Workspace.shared.current?.name ?? ""))
                await Workspace.shared.refresh()
                announceDataChanged()
                return true
            }
            // Something earlier is still missing (someone else changed it): back there.
            if let next = fresh.nextStep.flatMap(OnboardStep.init(rawValue:)), next != .work {
                Toast.error(L("Some answers need a look."))
                await enter(next)
            }
            return false
        } catch {
            if let api = error as? APIError, api.code == "rooms_required" {
                form.errors = ["rooms": api.message]
                Toast.error(api.message)
            } else {
                Toast.error(errorText(error, fallback: L("Could not save this step.")))
            }
            return false
        }
    }

    // MARK: Words

    /// How the Spaces step asks, in the business's own words (web rooms-setup.tsx `spaceWords`).
    static func spaceWords(_ areas: [String]) -> (title: String, question: String, meaning: String, why: String, one: String, many: String) {
        func noun(_ category: String) -> String {
            switch category {
            case "vet", "emergency": "consult"
            case "groomer": "table"
            case "trainer": "classroom"
            default: "space"
            }
        }
        let nouns = Set(areas.map(noun))
        switch nouns.count == 1 ? nouns.first! : "space" {
        case "consult":
            return (L("Your consult rooms"), L("How many consult rooms do you have?"), L("Each consult room, operating room or treatment room where you see a pet."),
                    L("So two visits never land in the same consult room at the same time."), L("Just one"), L("More than one"))
        case "table":
            return (L("Your tables and tubs"), L("How many grooming tables or tubs do you have?"), L("Each grooming table or tub where you work on a pet."),
                    L("So two visits never land on the same table at the same time."), L("Just one table"), L("More than one table"))
        case "classroom":
            return (L("Your class rooms"), L("How many rooms do you hold classes in?"), L("Each room or area where you hold a class."),
                    L("So two classes never land in the same room at the same time."), L("Just one"), L("More than one"))
        default:
            return (L("Your spaces"), L("How many spaces do you have?"), L("A space is a place where a visit happens: a consult room, a grooming table, a tub or a class room."),
                    L("So two visits never land in the same place at the same time."), L("Just one"), L("More than one"))
        }
    }
}
