//
//  StaffFit.swift
//  PawMiawNegocios
//
//  Who does a service, so a booking offers them first: "Does this service", each with their
//  title, then "Others on the team". The list each person has in Staff ("Services they do")
//  decides. Without one, or when this login can't read it, their title does ("Groomer"), and
//  without a title that says it, their role. The backend's rule for families is
//  lib/online-booking.ts `memberDoesService`; this only orders the list, it never refuses anyone.
//

import SwiftUI

protocol StaffPerson: Identifiable where ID == String {
    var staffName: String { get }
    var professionalTitle: String? { get }
    var role: String? { get }
    var effectivePermissions: [String]? { get }
}

@MainActor
enum StaffFit {
    private struct Answer: Decodable {
        struct Service: Decodable { let serviceId: String; let category: String?; let onlineBookable: Bool? }
        struct Member: Decodable { let memberId: String; let serviceIds: [String]? }
        let services: [Service]?
        let team: [Member]?
    }

    private static var clinic: String?
    private static var lists: [String: [String]] = [:]
    private static var categories: [String: String] = [:]
    /// The services Staff lets one tick (it lists the ones booked online).
    private static var listed: Set<String> = []

    /// Reads each person's services; a login that may not see them keeps the title and the role.
    static func load() async {
        let current = Workspace.shared.current?.clinicId
        if clinic != current { clinic = current; lists = [:]; categories = [:]; listed = [] }
        guard let answer: Answer = try? await API.get("/provider-online-booking/settings"), Workspace.shared.current?.clinicId == current else { return }
        lists = Dictionary((answer.team ?? []).map { ($0.memberId, $0.serviceIds ?? []) }, uniquingKeysWith: { first, _ in first })
        categories = Dictionary((answer.services ?? []).compactMap { service in service.category.map { (service.serviceId, $0) } }, uniquingKeysWith: { first, _ in first })
        listed = Set((answer.services ?? []).filter { $0.onlineBookable == true }.map(\.serviceId))
    }

    /// Words of a title that say its kind of work, in both languages (compared without accents).
    private static let words: [String: [String]] = [
        "vet": ["vet", "doctor", "cirujan", "surgeon", "mvz"],
        "groomer": ["groom", "estilis", "peluquer", "estetic"],
        "walker": ["walk", "pasead"],
        "trainer": ["train", "entrenad", "adiestrad", "etolog", "behavio"],
        "sitter": ["sitter", "cuidador", "ninera"],
    ]

    private static func kinds(of title: String?) -> Set<String> {
        guard let title = title?.nonEmpty?.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() else { return [] }
        return Set(words.filter { _, stems in stems.contains { title.contains($0) } }.keys)
    }

    /// What says that a person does it: their list, their title or a vet's role (`known`), or only
    /// that their role could (`could`: an owner without a title may sign records, and isn't always the vet).
    private enum Fit { case known, could, no }

    private static func fit<P: StaffPerson>(_ person: P, serviceId: String?, category: String?) -> Fit {
        let own = lists[person.id] ?? []
        if !own.isEmpty {
            if let serviceId = serviceId?.nonEmpty, listed.contains(serviceId) || own.contains(serviceId) { return own.contains(serviceId) ? .known : .no }
            // One that Staff can't tick (a group walk, a home stay): they do its kind.
            return category.map { kind in own.contains { categories[$0] == kind } } == true ? .known : .no
        }
        guard let category = category?.nonEmpty else { return .could }
        let titled = kinds(of: person.professionalTitle)
        if category == "vet" || category == "emergency" {
            guard (person.effectivePermissions ?? []).contains(Permission.recordsApprove.rawValue) else { return .no }
            if titled.contains("vet") || person.role == "vet" { return .known }
            return titled.isEmpty ? .could : .no
        }
        if !titled.isEmpty, words[category] != nil { return titled.contains(category) ? .known : .no }
        return person.role == "care_staff" || person.role == "support_staff" ? .could : .no
    }

    /// The people who do it, in the team's order: those known to, or, when nobody is, those who could.
    static func suggested<P: StaffPerson>(_ people: [P], serviceId: String?, category: String?) -> [P] {
        let fits = people.map { ($0, fit($0, serviceId: serviceId, category: category)) }
        let known = fits.filter { $0.1 == .known }.map(\.0)
        return known.isEmpty ? fits.filter { $0.1 == .could }.map(\.0) : known
    }

    /// The menu's two headings. With only one group there is nothing to separate: a plain list.
    static func sections<P: StaffPerson>(_ people: [P], serviceId: String?, category: String?) -> [(title: String, values: [String])] {
        let first = suggested(people, serviceId: serviceId, category: category).map(\.id)
        guard !first.isEmpty, first.count < people.count else { return [] }
        return [(L("Does this service"), first), (L("Others on the team"), people.map(\.id).filter { !first.contains($0) })]
    }

    static func titles<P: StaffPerson>(_ people: [P]) -> [String: String] {
        Dictionary(people.compactMap { person in person.professionalTitle?.nonEmpty.map { (person.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }
}

/// Choosing a person of the team for a service: who does it first, with their title. `empty`: the
/// entry for nobody ("Whoever is free", "Decide later"), over the groups.
struct StaffField<P: StaffPerson>: View {
    let label: String
    let people: [P]
    let serviceId: String?
    let category: String?
    @Binding var selection: String
    var empty: String? = nil
    var key: String? = nil
    var form: FormState? = nil
    var required = false
    var hint: String? = nil
    var hue: Hue? = nil

    var body: some View {
        MenuField(label: label, options: people.map { ($0.id, $0.staffName) }, selection: $selection, key: key, form: form, required: required,
                  icon: "user-round", hue: hue, hint: hint, none: empty.map { ("", $0) },
                  sections: StaffFit.sections(people, serviceId: serviceId, category: category), details: StaffFit.titles(people))
    }
}
