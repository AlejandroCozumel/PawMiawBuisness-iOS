//
//  SetupSave.swift
//  PawMiawNegocios
//
//  What each setup step checks and saves (the web's `next()` in setup/*-step.tsx).
//  Every save answers the whole setup state, which the next step opens from.
//

import SwiftUI

extension OnboardSetupModel {
    /// The button of the current screen.
    func next(form: FormState) async {
        guard !saving else { return }
        switch page {
        case .money: await saveRegion(form: form)
        case .business: await saveDetails(form: form)
        case .services: await saveServices(form: form)
        case .location: await saveLocation(form: form)
        case .spaces: await saveWork(form: form)
        }
    }

    /// The screen before, as it was left; what is written here stays too.
    func back() async {
        guard let index = OnboardPage.allCases.firstIndex(of: page), index > 0 else { return }
        keepDrafts()
        await enter(OnboardPage.allCases[index - 1])
    }

    /// Saved: the state the server answers, and this screen's draft is no longer needed.
    private func saved(_ page: OnboardPage, _ fresh: OnboardSetupState) {
        state = fresh
        forgetDraft(page)
    }

    // MARK: Country and money → PUT /provider-setup/region

    private func saveRegion(form: FormState) async {
        guard state?.canEditRegion != false else { return }
        if taxBps == nil { editingMoney = true }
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
            saved(.money, fresh)
            await Workspace.shared.refresh()
            await enter(.business)
        } catch {
            // A refusal is said at its field, so the fields open.
            if let api = error as? APIError, api.fields.keys.contains(where: { $0 != "country" }) { editingMoney = true }
            form.apply(error, known: ["country": "country", "currency": "currency", "defaultTaxRateBps": "tax"])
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
            ("name", cleanName.isEmpty ? L("Your business needs a name.") : nil),
            ("categories", categories.isEmpty ? L("Choose at least one thing you offer.") : nil),
            ("email", cleanEmail.isEmpty ? L("Email is required.") : (emailOk ? nil : L("Check the email address."))),
            ("phone", Self.phoneProblem(cleanPhone, international: true)),
            ("personName", person != nil && personName.trimmingCharacters(in: .whitespaces).isEmpty ? L("Add your name.") : nil),
            ("personPhone", person != nil ? Self.phoneProblem(personPhone, international: false) : nil),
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
            saved(.business, fresh)
            await Workspace.shared.refresh()
            await enter(.services)
        } catch {
            form.apply(error, known: ["name": "name", "email": "email", "phone": "phone", "enabledCategories": "categories"])
        }
    }

    // MARK: The services → PUT /provider-setup/business

    private func saveServices(form: FormState) async {
        // A business that only boards or does daycare may have none: its nights and days live in Stays.
        guard form.check(categoriesWithoutServices.map { ("services-\($0)", LF("Tick at least one service of %@", categoryName($0))) }), let business = state?.business else { return }
        saving = true
        defer { saving = false }
        do {
            let fresh: OnboardSetupState = try await API.put("/provider-setup/business", body: [
                "name": business.name, "email": business.email, "phone": business.phone?.nonEmpty,
                "enabledCategories": offeredCategories,
                "services": chosenServices,
            ])
            saved(.services, fresh)
            await Workspace.shared.refresh()
            await enter(.location)
        } catch {
            form.apply(error, known: ["services": "services-\(offeredCategories.first ?? "")"])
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
        // Not asked either: it stays as it is.
        let buffer = availability?.defaultBufferMinutes ?? 0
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
            saved(.location, fresh)
            await Workspace.shared.refresh()
            await enter(.spaces)
        } catch {
            if let api = error as? APIError, api.code == "invalid_timezone" {
                form.point("timezone", api.message)
            } else if let api = error as? APIError, api.code == "hours_required" {
                form.point("hours", api.message)
            } else {
                form.apply(error, known: ["address": "address", "timezone": "timezone", "weeklySchedule": "hours"])
            }
        }
    }

    // MARK: How you work → rooms, the stay space, PUT /provider-setup/work

    /// Adds the room written for an area (POST /provider-rooms), for its offered services only.
    /// The rooms are read again first, so a press repeated after a lost answer never makes two.
    func addRoom(_ category: String) async throws {
        let ids = serviceIds(category)
        guard let new = adding[category], !new.typed.isEmpty, !ids.isEmpty else { return }
        let kind = Self.roomKind(category)
        rooms = try await API.get("/provider-rooms")
        // Another room with that name is not the same one: the server says the name is taken.
        if !activeRooms.contains(where: { Self.sameName($0.name, new.typed) && $0.kind == kind && $0.capacity == new.capacity && Set($0.serviceIds ?? []) == Set(ids) }) {
            let _: OnboardRoom = try await API.post("/provider-rooms", body: [
                "name": new.typed, "kind": kind, "capacity": new.capacity, "serviceIds": ids,
            ])
            rooms = try await API.get("/provider-rooms")
        }
        adding[category] = nil
    }

    /// Adds the stay space written (POST /provider-stays/units); its rates come later, in Stays.
    func addStaySpace() async throws {
        guard let new = adding[Self.staySpace], !new.typed.isEmpty else { return }
        units = try await API.get("/provider-stays/units")
        if !activeUnits.contains(where: { Self.sameName($0.name ?? "", new.typed) && $0.kind == stayKind && $0.capacity == new.capacity }) {
            let _: OnboardStayUnit = try await API.post("/provider-stays/units", body: stayUnit(new.typed, capacity: new.capacity))
            units = try await API.get("/provider-stays/units")
        }
        adding[Self.staySpace] = nil
    }

    private static func sameName(_ a: String, _ b: String) -> Bool {
        a.trimmingCharacters(in: .whitespaces).compare(b, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame
    }

    private var stayKind: String { offersBoarding ? "suite" : "playroom" }

    private func stayUnit(_ name: String, capacity: Int) -> [String: Any?] {
        ["name": name, "kind": stayKind, "species": "any", "capacity": capacity, "nightlyRateCents": 0, "dayRateCents": 0, "notes": nil]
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
        return rules
    }

    /// "One place": the stays' single space, made or resized before the step so the server finds it.
    private func saveOnePlace() async throws {
        units = try await API.get("/provider-stays/units")
        guard let existing = activeUnits.first else {
            let made: OnboardStayUnit = try await API.post("/provider-stays/units", body: stayUnit(L("Our place"), capacity: stayCapacity))
            units.append(made)
            return
        }
        // Several were made (here before, or on the web): theirs stay as they are.
        guard activeUnits.count == 1 else { return }
        let needsKind = offersBoarding && existing.kind == "playroom"
        guard existing.capacity != stayCapacity || needsKind else { return }
        var values: [String: Any?] = ["capacity": stayCapacity]
        if needsKind { values["kind"] = stayKind }
        let _: OnboardStayUnit = try await API.patch("/provider-stays/units/\(existing.id)", body: values)
    }

    private func saveWork(form: FormState) async {
        let asks = !placeAreas.isEmpty
        let rooming = asks && usesRooms == "yes"
        guard form.check([("rooms", asks && usesRooms.isEmpty ? L("Choose one of the two") : nil), ("stays", staysMissing)] + stayProblems) else { return }
        saving = true
        defer { saving = false }
        do {
            // A space written and not added yet is added now.
            if rooming { for area in placeAreas { try await addRoom(area) } }
            if offersStays {
                if severalPlaces { try await addStaySpace() } else { try await saveOnePlace() }
            }
            let availability = state?.location?.availability
            var body: [String: Any?] = [
                "usesRooms": rooming,
                "allowOnlineBooking": allowOnline,
                // Not asked: how soon and how far ahead stay as they are (Availability has them).
                "minBookingNoticeMinutes": availability?.minBookingNoticeMinutes ?? 0,
                "bookingHorizonDays": availability?.bookingHorizonDays,
                "onlineConfirmMode": confirmMode,
            ]
            if !rooming { body["maxConcurrentVisits"] = min(10, max(1, capacity)) }
            if offersStays {
                var times: [String: Any] = [:]
                if offersBoarding { times["checkInTime"] = checkIn; times["checkOutTime"] = checkOut }
                if offersDaycare { times["daycareStartTime"] = daycareStart; times["daycareEndTime"] = daycareEnd }
                body["stayTimes"] = times
            }
            let fresh: OnboardSetupState = try await API.put("/provider-setup/work", body: body)
            saved(.spaces, fresh)
            if fresh.setupCompletedAt != nil {
                // The workspace opens from the ready page: reading it again here would open it at once.
                drafts = OnboardDrafts()
                drafts.store(key)
                key = ""
                ready = true
                return
            }
            // Something earlier is still missing (someone else changed it): back there.
            let next = startPage(fresh)
            if next != .spaces { Toast.error(L("Some answers need a look.")) }
            await enter(next)
        } catch {
            if let api = error as? APIError, api.code == "rooms_required" {
                form.point("rooms", api.message)
            } else if let api = error as? APIError, api.code == "stays_required" {
                form.point("stays", api.message)
            } else {
                form.apply(error, known: ["maxConcurrentVisits": "rooms", "stayTimes": "checkIn"])
            }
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
