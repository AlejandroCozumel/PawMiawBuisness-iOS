//
//  ClientPetPicker.swift
//  PawMiawNegocios
//
//  Who something is for (web client-pet-picker.tsx): the one picker of every drawer that starts with
//  a family: booking, a stay, a home stay, admitting, a prescription, a bill, the Store.
//
//  The owner's design (29 Dec 2026, the same on Android and the web): one flat list on the whole
//  drawer, each client with their pets as buttons under the name. A tap on a pet chooses the pet and
//  its client at once; where a client is enough, so is a tap on the client. What was chosen, or what
//  is missing, is said at the bottom of the drawer (`ModalChoice`). Inside a longer form (`inline`)
//  the list is short, and folds to the chosen client.
//
//  Search, the same everywhere: the server searches (`GET /provider-clients`), 250 ms after typing
//  stops, from 2 characters; under that the most recent clients show. Results come 20 at a time and
//  load on as the list scrolls. A client who was handed in stays on top.
//

import SwiftUI

struct PickedPet: Codable, Identifiable, Hashable {
    let id: String
    let petName: String?
    let petSpecies: String?
    let petBreed: String?
    let photoUrl: String?
    let status: String?
    var microchipNumber: String? = nil
    var weight: Double? = nil

    var name: String { petName ?? "" }
}

struct PickedClient: Codable, Identifiable, Hashable {
    let id: String
    let ownerName: String?
    let ownerEmail: String?
    let ownerPhone: String?
    let householdId: String?
    let photoUrl: String?
    let status: String?
    let pets: [PickedPet]?
    var petCount: Int? = nil
    /// The last and the next visit, and what they owe; only from the server's list.
    var activity: ClientsClientActivity? = nil

    var name: String { ownerName ?? "" }
    var activePets: [PickedPet] { (pets ?? []).filter { $0.status != "archived" } }
}

extension PickedClient {
    init(_ client: ClientsClient) {
        self.init(id: client.id, ownerName: client.ownerName, ownerEmail: client.ownerEmail, ownerPhone: client.ownerPhone,
                  householdId: client.householdId, photoUrl: client.photoUrl, status: client.status,
                  pets: client.allPets.map {
                      PickedPet(id: $0.id, petName: $0.petName, petSpecies: $0.petSpecies, petBreed: $0.petBreed, photoUrl: $0.photoUrl,
                                status: $0.status, microchipNumber: $0.microchipNumber, weight: $0.weight)
                  }, petCount: client.petCount, activity: client.activity)
    }
}

enum ClientSearch {
    /// Searches start at two characters (one matches almost everyone).
    static let minimumCharacters = 2
    static let pageSize = 20
    static let debounce: Duration = .milliseconds(250)

    /// The text worth sending, or nil (show the most recent clients).
    static func query(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count >= minimumCharacters ? trimmed : nil
    }
}

/// What a sheet says about one client in the picker's list (web `ClientRowState`): left out
/// (the client a pet is already with), shown but not choosable, and a line under the contact.
struct ClientRowState {
    var hidden = false
    var disabled = false
    var note: String? = nil

    static let hidden = ClientRowState(hidden: true)
}

struct ClientPetPicker: View {
    enum Pets { case none, one, several }

    @Binding var client: PickedClient?
    @Binding var petIds: [String]
    var pets: Pets = .one
    var petRequired: Bool = false
    var key: String = "client"
    var petKey: String = "pet"
    var form: FormState? = nil
    /// Only this member's clients (a vet who sees only their own).
    var assignedMemberId: String? = nil
    /// A line under a pet (why a room won't take it) and whether it can't be chosen.
    var petNote: ((PickedPet) -> (text: String, disabled: Bool)?)? = nil
    /// Said with the choice: with several pets, how they go together; with one that may be left out, when to.
    var petHint: String? = nil
    /// Each client's row: hidden, disabled, a note (web `rowState`). Hidden ones leave the count too.
    var rowState: ((PickedClient) -> ClientRowState?)? = nil
    /// Offer someone new (web `canAdd`): off where the client must already exist.
    var canAdd: Bool = true
    /// What the list says when nobody is there and nothing was searched.
    var emptyText: String? = nil
    /// Only clients whose family isn't on PawMiaw (web `unlinked`).
    var unlinked: Bool = false
    /// Among other questions: a few clients at a time, folded to the chosen one.
    var inline: Bool = false

    @State private var search = ""
    @State private var found: [PickedClient] = []
    @State private var total: Int?
    @State private var hasMore = false
    @State private var loading = false
    @State private var asked: String?
    /// `inline`: the list is open; once someone is chosen it folds to them.
    @State private var listOpen = true
    /// `inline`: how many clients show.
    @State private var limit = Self.inlineRows
    /// The new-client form over this drawer, started with what was typed.
    @State private var adding: NewClient?
    /// The new-pet form of a client who has none.
    @State private var addingPet: ClientsClient?
    @State private var openingPet: String?
    /// Clients whose every pet is shown.
    @State private var unfolded: Set<String> = []
    /// Room for the pets beside their person (an iPad, an open phone) instead of under them.
    @State private var wide = false
    @Environment(\.modalSide) private var side
    @ObservedObject private var workspace = Workspace.shared

    private static let inlineRows = 5
    /// Pets shown per client before "+12".
    private static let petsShown = 8

    /// The same people as "Add client" on Clients: the server asks for all three.
    private var mayAdd: Bool {
        canAdd && workspace.can(.clientsCreate) && workspace.can(.petsCreate) && workspace.canAny(.clientsAssignSelf, .clientsAssignAnyone)
    }

    private struct NewClient: Identifiable {
        let typed: String
        let id = UUID()
    }

    private var query: String? { ClientSearch.query(search) }
    private var problem: String? { form?.error(key) ?? (petKey == key ? nil : form?.error(petKey)) }

    /// The chosen client first when the search didn't find them, then what it found; hidden rows left out.
    private var shown: [PickedClient] {
        let visible = found.filter { rowState?($0)?.hidden != true }
        guard let client, !found.contains(where: { $0.id == client.id }) else { return visible }
        return [client] + visible
    }

    /// The server's count, less the rows a drawer hides (web: `total - hiddenCount`).
    private var resultCount: Int {
        let hidden = found.filter { rowState?($0)?.hidden == true }.count
        return max(0, (total ?? found.count) - hidden)
    }

    var body: some View {
        Group {
            if inline {
                if let client, !listOpen { folded(client) } else { inlineList }
            } else {
                fullList
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= 520 } action: { wide = $0 }
        .animation(.timingCurve(0.22, 1, 0.36, 1, duration: 0.3), value: listOpen)
        .preference(key: ModalChoiceKey.self, value: inline ? nil : choice)
        // A client handed in (a pet's page, a follow-up) starts folded.
        .onAppear { if client != nil { listOpen = false } }
        .onChange(of: client?.id) { _, id in if id == nil { listOpen = true } }
        .task(id: "\(query ?? "")|\(assignedMemberId ?? "")|\(unlinked)") {
            if asked != nil { try? await Task.sleep(for: ClientSearch.debounce) }
            guard !Task.isCancelled else { return }
            await load(reset: true)
        }
        .sheet(item: $adding) { new in
            ClientsCreateSheet(typed: new.typed, choosing: true, onOpenClient: { id in Task { await choose(id) } }) { created in
                choose(PickedClient(created))
            }
        }
        .sheet(item: $addingPet) { owner in
            ClientsAddPetSheet(client: owner) { saved in
                let entry = PickedClient(saved)
                if let index = found.firstIndex(where: { $0.id == entry.id }) { found[index] = entry }
                choose(entry)
            }
        }
    }

    /// What the bottom of the drawer says.
    private var choice: ModalChoice {
        let chosen = client?.activePets.filter { petIds.contains($0.id) } ?? []
        guard let client, pets == .none || !petRequired || !chosen.isEmpty else {
            let hint = switch pets {
            case .none: L("Tap a client to continue")
            case .one: petRequired ? L("Tap a pet to continue") : L("Tap a client, or one of their pets")
            case .several: L("Tap one or more pets to continue")
            }
            return ModalChoice(hint: hint)
        }
        guard !chosen.isEmpty else { return ModalChoice(title: client.name, detail: pets == .none ? nil : petHint) }
        let together = chosen.count > 1 ? petHint : nil
        return ModalChoice(title: chosen.map(\.name).formatted(.list(type: .and).locale(.app)),
                           detail: [client.name, together].compactMap { $0?.nonEmpty }.joined(separator: " · "), pets: chosen)
    }

    // MARK: The list

    /// The whole drawer: the search stays at the top while the clients scroll under it.
    private var fullList: some View {
        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
            Section {
                rows(shown)
                if loading && !shown.isEmpty { ProgressView().tint(Theme.blue).frame(maxWidth: .infinity).padding(.vertical, 12) }
                addTyped.padding(.horizontal, side).padding(.top, 8)
            } header: {
                VStack(alignment: .leading, spacing: 0) {
                    searchField
                    if let problem { FieldError(problem).padding(.top, 8) }
                    listHead
                }
                .padding(.horizontal, side)
                .padding(.top, 8)
                .background(Theme.surface)
            }
        }
        .padding(.horizontal, -side)
        // The search keeps this space from the drawer's header while the list scrolls under it.
        .padding(.top, -8)
        .id(key)
        .background(alignment: .top) { if petKey != key { Color.clear.frame(height: 1).id(petKey) } }
    }

    private var inlineList: some View {
        VStack(alignment: .leading, spacing: 0) {
            searchField
            if let problem { FieldError(problem).padding(.top, 8) }
            listHead
            rows(Array(shown.prefix(limit)))
            if shown.count > limit || hasMore {
                PMButton(L("Show more"), systemImage: "chevron-down", variant: .ghost, size: .compact, fullWidth: true, isWorking: loading, tint: Theme.blue) {
                    limit += Self.inlineRows
                    if limit > shown.count, hasMore { Task { await load(reset: false) } }
                }
            }
            addTyped.padding(.top, 8)
        }
        .id(key)
    }

    private var searchField: some View {
        SearchField(prompt: L("Pet, client or phone"), text: $search, height: 52, shape: .drawer, invalid: problem != nil)
    }

    /// "Recent" with the way to add someone; what was searched, with how many there are.
    private var listHead: some View {
        HStack(spacing: 12) {
            Text(query == nil ? L("Recent@clients") : LP(resultCount, "%d client", "%d clients"))
                .font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkSoft)
            Spacer(minLength: 0)
            if mayAdd, query == nil {
                PMButton(L("New client"), systemImage: "plus", variant: .link, size: .modal) { adding = NewClient(typed: "") }
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private func rows(_ entries: [PickedClient]) -> some View {
        if entries.isEmpty {
            Group {
                if loading || asked == nil {
                    HStack(spacing: 10) { ProgressView().tint(Theme.blue); Text(L("Searching clients…")) }
                } else {
                    Text(query.map { LF("Nobody matches “%@”.", $0) } ?? emptyText ?? (workspace.can(.clientsAssignAnyone) ? L("No clients exist yet. Add a client and their pet first.") : L("You have no clients of your own yet.")))
                }
            }
            .font(Theme.text(15)).foregroundStyle(Theme.inkSoft)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, side).padding(.vertical, 16)
        }
        ForEach(entries) { entry in
            row(entry, first: entry.id == entries.first?.id)
                .onAppear { if !inline, entry.id == shown.last?.id, hasMore, !loading { Task { await load(reset: false) } } }
        }
    }

    /// Someone new (a walk-in): added here with what was typed, without leaving what is being made.
    @ViewBuilder private var addTyped: some View {
        if mayAdd, let query, !loading {
            Button { adding = NewClient(typed: query) } label: {
                HStack(spacing: 8) {
                    Glyph("plus", size: 18)
                    Text(LF("Add “%@” as a new client", query)).lineLimit(2).multilineTextAlignment(.leading)
                }
                .font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.blue)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 52)
                .overlay(Capsule().strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4])))
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }

    // MARK: A client

    private func row(_ entry: PickedClient, first: Bool) -> some View {
        let state = rowState?(entry)
        let chosen = entry.id == client?.id
        let off = state?.disabled == true && !chosen
        let sides = wide ? AnyLayout(HStackLayout(alignment: .center, spacing: 20)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
        return VStack(alignment: .leading, spacing: 0) {
            if !first { Rectangle().fill(Theme.borderSoft).frame(height: 1).padding(.horizontal, side).opacity(chosen ? 0 : 1) }
            sides {
                Button { choose(entry) } label: { who(entry, chosen: chosen, note: state?.note) }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
                if pets != .none { petButtons(entry).frame(maxWidth: .infinity, alignment: .leading) }
            }
            .padding(.vertical, 14)
            .padding(.horizontal, side == 0 ? 12 : side)
            .background(chosen ? AnyShapeStyle(Theme.blueWash) : AnyShapeStyle(Color.clear), in: RoundedRectangle(cornerRadius: side == 0 ? Theme.boxRadius : 0, style: .continuous))
        }
        .disabled(off)
        .opacity(off ? 0.55 : 1)
    }

    private func who(_ entry: PickedClient, chosen: Bool, note: String?) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                MatchText(text: entry.name, query: query ?? "").font(Theme.text(17, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    .multilineTextAlignment(.leading)
                if let line = contact(entry) {
                    MatchText(text: line, query: query ?? "").font(Theme.text(14)).foregroundStyle(Theme.inkSoft).lineLimit(2).multilineTextAlignment(.leading)
                } else {
                    Chip.missing(L("No contact yet"))
                }
                if pets == .none, let names = entry.activePets.map(\.name).joined(separator: ", ").nonEmpty {
                    HStack(spacing: 6) {
                        Glyph("paw-print", size: 14)
                        MatchText(text: names, query: query ?? "").lineLimit(1)
                    }
                    .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                }
                if let note = note?.nonEmpty {
                    Text(note).font(Theme.text(13, weight: .semibold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
            if let owed = entry.activity?.owedAmount, owed > 0 {
                Text(LF("Owes %@", Money.short(owed, currency: entry.activity?.currency)))
                    .font(Theme.text(12.5, weight: .bold)).foregroundStyle(Theme.coralText)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(Theme.coralWash, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            if pets == .none { ChoiceTick(on: chosen) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    /// The phone (the email when that is what was searched, or all there is), then the visit that says who they are.
    private func contact(_ entry: PickedClient) -> String? {
        let email = entry.ownerEmail?.nonEmpty
        let phone = entry.ownerPhone?.nonEmpty.map { PhoneText.display($0) }
        let searchedEmail = email.map { mail in query.map { matchParts(mail, $0).contains(where: \.hit) } ?? false } ?? false
        guard let main = searchedEmail ? email : phone ?? email else { return nil }
        let visit: String? = if let next = DateText.parse(entry.activity?.nextVisitAt) {
            LF("Next visit %@", DateText.dayInText(next))
        } else if let last = DateText.parse(entry.activity?.lastVisitAt) {
            LF("Last visit %@", DateText.dayInText(last))
        } else { nil }
        return [main, visit].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: Their pets

    @ViewBuilder private func petButtons(_ entry: PickedClient) -> some View {
        let all = entry.activePets
        // The pet that was searched for comes first, so it is never among the "+2".
        let ordered = query.map { text in
            let hits = all.filter { matchParts($0.name, text).contains(where: \.hit) }
            return hits + all.filter { pet in !hits.contains(where: { $0.id == pet.id }) }
        } ?? all
        let open = unfolded.contains(entry.id) || all.count <= Self.petsShown
        let list = open ? ordered : ordered.enumerated().filter { $0.offset < Self.petsShown || petIds.contains($0.element.id) }.map(\.element)
        if all.isEmpty {
            if canAdd, workspace.can(.petsCreate) {
                Button { Task { await openPetForm(entry.id) } } label: {
                    HStack(spacing: 6) {
                        if openingPet == entry.id { ProgressView().controlSize(.small) } else { Glyph("plus", size: 16) }
                        Text(L("Add a pet"))
                    }
                    .font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.blue)
                    .padding(.horizontal, 14).frame(height: 44)
                    .overlay(Capsule().strokeBorder(Theme.borderStrong, style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4])))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(openingPet != nil)
            } else {
                Text(L("This client has no pets yet.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                FlowLayout(spacing: 8) {
                    ForEach(list) { pet in
                        PetButton(pet: pet, on: petIds.contains(pet.id), query: query ?? "", disabled: petNote?(pet)?.disabled == true) { tap(pet, of: entry) }
                    }
                    if !open {
                        Button { unfolded.insert(entry.id) } label: {
                            Text(verbatim: "+\(all.count - list.count)").font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.blue)
                                .padding(.horizontal, 14).frame(height: 44).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(L("Show more"))
                    }
                }
                ForEach(list.compactMap { pet in petNote?(pet).map { (pet, $0) } }, id: \.0.id) { pet, note in
                    Text("\(pet.name): \(note.text)").font(Theme.text(13)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// `inline`: the chosen client and their pets, with the way back to the list.
    private func folded(_ chosen: PickedClient) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(chosen.name).font(Theme.text(17, weight: .bold)).foregroundStyle(Theme.inkStrong)
                    if let line = contact(chosen) { Text(line).font(Theme.text(14)).foregroundStyle(Theme.inkSoft) }
                }
                Spacer(minLength: 0)
                PMButton(L("Change"), variant: .link, size: .small) { listOpen = true }
                    .accessibilityHint(L("Opens the list to choose another client"))
            }
            if pets != .none { petButtons(chosen) }
            if let problem { FieldError(problem) }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.blueWash, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .id(key)
    }

    // MARK: Choosing

    /// A tap on the client: them, with their only pet; a second tap un-chooses.
    private func choose(_ entry: PickedClient) {
        form?.clear(key)
        if entry.id == client?.id {
            if !inline { client = nil; petIds = [] }
            listOpen = false
            return
        }
        client = entry
        let available = entry.activePets.filter { petNote?($0)?.disabled != true }
        petIds = pets != .none && available.count == 1 ? [available[0].id] : []
        listOpen = false
    }

    /// A tap on a pet: the pet and its client at once.
    private func tap(_ pet: PickedPet, of entry: PickedClient) {
        form?.clear(key)
        form?.clear(petKey)
        if entry.id != client?.id {
            client = entry
            petIds = [pet.id]
        } else if petIds.contains(pet.id) {
            petIds.removeAll { $0 == pet.id }
        } else if pets == .several {
            petIds.append(pet.id)
        } else {
            petIds = [pet.id]
        }
        listOpen = false
    }

    /// Someone already on file, found while adding: they are the one.
    private func choose(_ id: String) async {
        do { choose(try await API.get("/provider-clients/\(id)") as PickedClient) } catch { Toast.error(error) }
    }

    private func openPetForm(_ id: String) async {
        openingPet = id
        defer { openingPet = nil }
        do { addingPet = try await API.get("/provider-clients/\(id)") as ClientsClient } catch { Toast.error(error) }
    }

    // MARK: Loading

    private func load(reset: Bool) async {
        let text = query
        if reset { asked = text ?? "" }
        loading = true
        defer { loading = false }
        let offset = reset ? 0 : found.count
        let page: Page<PickedClient>? = try? await API.get("/provider-clients", query: [
            "limit": String(ClientSearch.pageSize),
            "offset": String(offset),
            "search": text,
            "assignedOrganizationMemberId": assignedMemberId,
            "unlinked": unlinked ? "true" : nil,
        ])
        // A slower answer for an older search never replaces a newer one.
        guard text == query else { return }
        let items = page?.items ?? []
        found = reset ? items : found + items.filter { item in !found.contains(where: { $0.id == item.id }) }
        total = page?.total
        hasMore = page?.hasMore ?? (items.count == ClientSearch.pageSize)
    }
}

/// A pet as a button: its face and its name; chosen, filled blue with a check.
private struct PetButton: View {
    let pet: PickedPet
    let on: Bool
    let query: String
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                PetAvatar(name: pet.name, species: pet.petSpecies, photoURL: pet.photoUrl, size: 34)
                    .overlay {
                        if on { Circle().fill(Theme.onBlue); Glyph("check", size: 19).foregroundStyle(Theme.blue) }
                    }
                Group {
                    if on { Text(pet.name) } else { MatchText(text: pet.name, query: query) }
                }
                .font(Theme.text(15.5, weight: .bold)).lineLimit(1)
                .foregroundStyle(on ? Theme.onBlue : Theme.inkStrong)
            }
            .padding(.leading, 5).padding(.trailing, 15)
            .frame(height: 46)
            .background(on ? Theme.blue : Theme.surface, in: Capsule())
            .overlay(Capsule().strokeBorder(on ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .disabled(disabled && !on)
        .opacity(disabled && !on ? 0.5 : 1)
        .animation(.easeOut(duration: 0.15), value: on)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([pet.name, PickerSpecies.label(pet.petSpecies)].compactMap { $0?.nonEmpty }.joined(separator: ", "))
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

/// A text split where the searched words are, to mark them (web `lib/match-parts.ts`): without
/// accents or case, as the server searches ("jose" marks "José"), and always in the text's own
/// letters. Each folded letter remembers the letter it came from, since folding can change how
/// many there are.
func matchParts(_ text: String, _ query: String) -> [(text: String, hit: Bool)] {
    func fold(_ value: String) -> [Character] {
        Array(value.folding(options: .diacriticInsensitive, locale: nil).lowercased())
    }
    let words = query.split(whereSeparator: \.isWhitespace).map { fold(String($0)) }.filter { !$0.isEmpty }
    guard !words.isEmpty, !text.isEmpty else { return [(text, false)] }

    let letters = Array(text)
    var folded: [Character] = []
    var from: [Int] = []
    for (index, letter) in letters.enumerated() {
        let plain = fold(String(letter))
        folded.append(contentsOf: plain)
        from.append(contentsOf: Array(repeating: index, count: plain.count))
    }

    var hits = Set<Int>()
    for word in words where word.count <= folded.count {
        var at = 0
        while at + word.count <= folded.count {
            if Array(folded[at..<(at + word.count)]) == word {
                for index in from[at]...from[at + word.count - 1] { hits.insert(index) }
                at += word.count
            } else {
                at += 1
            }
        }
    }

    var parts: [(text: String, hit: Bool)] = []
    for (index, letter) in letters.enumerated() {
        let hit = hits.contains(index)
        if let last = parts.last, last.hit == hit {
            parts[parts.count - 1].text.append(letter)
        } else {
            parts.append((String(letter), hit))
        }
    }
    return parts
}

/// The text with what was searched for marked on butter (web `Match`).
struct MatchText: View {
    let text: String
    let query: String

    var body: some View {
        var marked = AttributedString()
        for part in matchParts(text, query) {
            var piece = AttributedString(part.text)
            if part.hit { piece.backgroundColor = Hue.butter.color.opacity(0.55) }
            marked += piece
        }
        return Text(marked)
    }
}

/// The species' word (web getPetSpeciesLabel).
enum PickerSpecies {
    static func label(_ species: String?) -> String? {
        switch species?.lowercased() {
        case "dog": L("Dog")
        case "cat": L("Cat")
        case "bird": L("Bird")
        case "rabbit": L("Rabbit")
        case "fish": L("Fish")
        case "reptile": L("Reptile")
        case "rodent": L("Rodent")
        case nil, "": nil
        default: L("Other")
        }
    }
}
