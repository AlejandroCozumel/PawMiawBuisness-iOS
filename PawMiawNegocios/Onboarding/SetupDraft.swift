//
//  SetupDraft.swift
//  PawMiawNegocios
//
//  What someone typed in setup and hasn't saved yet: going back, or the app being closed, never
//  loses it. One draft per account and business, on this device; only the steps that differ from
//  what the server has are kept. It goes away when setup finishes or the person signs out.
//

import SwiftUI

/// Setup's screens, in order: each is one bar of the header (the plan was the first).
enum OnboardPage: String, CaseIterable, Codable {
    case money, business, services, location, spaces

    var step: OnboardStep {
        switch self {
        case .money: .region
        case .business, .services: .business
        case .location: .location
        case .spaces: .work
        }
    }

    /// Its bar: the plan is number 0.
    var bar: Int { (Self.allCases.firstIndex(of: self) ?? 0) + 1 }

    static var names: [String] {
        [L("Plan@setup"), L("Money@setup"), L("Business@setup"), L("Services@setup"), L("Location@setup"), L("Spaces@setup")]
    }
}

struct OnboardDrafts: Codable, Equatable {
    struct Money: Codable, Equatable {
        var country: String, currency: String, tax: String, included: Bool, language: String, cashAlert: Int?
    }
    struct Business: Codable, Equatable {
        var personName: String, personPhone: String, name: String, email: String, phone: String, categories: [String]
    }
    struct Services: Codable, Equatable {
        var services: [String: OnboardSetupModel.ServiceDraft]
        /// The kinds of care whose usual services were offered already.
        var ticked: Set<String>
    }
    struct Location: Codable, Equatable {
        var address: String, timezone: String, week: [TeamDay]
    }
    struct Spaces: Codable, Equatable {
        var usesRooms: String, capacity: Int, stayPlace: OnboardSetupModel.StayPlace, stayCapacity: Int
        var checkIn: String, checkOut: String, daycareStart: String, daycareEnd: String
        var allowOnline: Bool, confirmMode: String
        /// A space being written and not added yet, by kind of care ("stay" for the stays').
        var adding: [String: OnboardSetupModel.NewSpace]
    }

    var money: Money?
    var business: Business?
    var services: Services?
    var location: Location?
    var spaces: Spaces?

    var isEmpty: Bool { money == nil && business == nil && services == nil && location == nil && spaces == nil }

    // MARK: On this device

    private static let prefix = "pawmiaw.negocios.setup-draft."

    static func read(_ key: String) -> OnboardDrafts {
        guard let data = UserDefaults.standard.data(forKey: prefix + key),
              let drafts = try? JSONDecoder().decode(OnboardDrafts.self, from: data) else { return OnboardDrafts() }
        return drafts
    }

    func store(_ key: String) {
        if !isEmpty, let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.prefix + key)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.prefix + key)
        }
    }

    /// Signed out: nobody else on this device finds what was typed.
    static func clearAll() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }
}

extension OnboardSetupModel {
    /// The five screens as they are now.
    var written: OnboardDrafts {
        OnboardDrafts(
            money: .init(country: country, currency: currency, tax: tax, included: included, language: language, cashAlert: cashAlert),
            business: .init(personName: personName, personPhone: personPhone, name: name, email: email, phone: phone, categories: categories),
            services: .init(services: services, ticked: ticked),
            location: .init(address: address, timezone: timezone, week: week),
            spaces: .init(usesRooms: usesRooms, capacity: capacity, stayPlace: stayPlace, stayCapacity: stayCapacity, checkIn: checkIn, checkOut: checkOut,
                          daycareStart: daycareStart, daycareEnd: daycareEnd, allowOnline: allowOnline, confirmMode: confirmMode, adding: adding)
        )
    }

    /// Puts back what was typed on a screen the last time.
    func restore(_ page: OnboardPage) {
        switch page {
        case .money:
            guard let d = drafts.money else { return }
            country = d.country; currency = currencyLocked ? currency : d.currency; tax = d.tax; included = d.included; language = d.language; cashAlert = d.cashAlert
        case .business:
            guard let d = drafts.business else { return }
            personName = d.personName; personPhone = d.personPhone; name = d.name; email = d.email; phone = d.phone; categories = d.categories
        case .services:
            guard let d = drafts.services else { return }
            services.merge(d.services) { _, typed in typed }
            ticked = d.ticked
        case .location:
            guard let d = drafts.location else { return }
            address = d.address; timezone = d.timezone; week = d.week
        case .spaces:
            guard let d = drafts.spaces else { return }
            usesRooms = d.usesRooms; capacity = d.capacity; stayPlace = d.stayPlace; stayCapacity = d.stayCapacity
            checkIn = d.checkIn; checkOut = d.checkOut; daycareStart = d.daycareStart; daycareEnd = d.daycareEnd
            allowOnline = d.allowOnline; confirmMode = d.confirmMode; adding = d.adding
        }
    }

    /// Keeps what is typed and not saved: the screens opened since their last save that differ from what the server had.
    func keepDrafts() {
        guard !key.isEmpty, state != nil else { return }
        let now = written
        var kept = drafts
        if opened.contains(.money) { kept.money = now.money == base.money ? nil : now.money }
        if opened.contains(.business) { kept.business = now.business == base.business ? nil : now.business }
        if opened.contains(.services) { kept.services = now.services == base.services ? nil : now.services }
        if opened.contains(.location) { kept.location = now.location == base.location ? nil : now.location }
        if opened.contains(.spaces) { kept.spaces = now.spaces == base.spaces ? nil : now.spaces }
        guard kept != drafts else { return }
        drafts = kept
        kept.store(key)
    }

    /// A saved screen has no draft: it opens again from what the server has.
    func forgetDraft(_ page: OnboardPage) {
        opened.remove(page)
        switch page {
        case .money: drafts.money = nil
        case .business: drafts.business = nil
        case .services: drafts.services = nil
        case .location: drafts.location = nil
        case .spaces: drafts.spaces = nil
        }
        drafts.store(key)
    }
}
