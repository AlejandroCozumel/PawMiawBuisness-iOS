//
//  SchedGroomRequest.swift
//  PawMiawNegocios
//
//  "Lo que pidió el dueño" on the business side (web care/groom-request-staff.tsx,
//  groom-request-fields.tsx, lib/groom-request.ts): the booking sheet's
//  section (one request per pet booked, "same as last time" first when there
//  is an earlier groom), the visit page's "Today's request" card with the
//  extras on the bill against what the owner authorized, and its edit sheet.
//

import SwiftUI

// MARK: - Words

enum SchedGroomWords {
    static let areas = ["face", "feet", "tail", "body", "sanitary"]
    static let extras = ["dematting", "flea_bath", "deshedding", "teeth", "glands"]
    static let photoLimit = 3

    static func style(_ value: String) -> String {
        switch value {
        case "puppy": L("Puppy cut")
        case "shave": L("Shave")
        case "breed": L("Breed standard")
        case "tidy": L("Just a tidy")
        default: L("Other")
        }
    }

    static func area(_ value: String) -> String {
        switch value {
        case "face": L("Face")
        case "feet": L("Feet")
        case "tail": L("Tail")
        case "body": L("Body")
        default: L("Sanitary area")
        }
    }

    static func service(_ value: String) -> String { SvcReportText.option(value) }

    /// "Puppy cut — round ears", or the free text alone.
    static func cut(_ style: String?, _ text: String?) -> String? {
        let label = style.flatMap { $0 == "other" ? nil : Self.style($0) }
        let detail = text?.nonEmpty
        if let label, let detail, detail.lowercased().hasPrefix(label.lowercased()) { return detail }
        if let label, let detail { return "\(label) — \(detail)" }
        return label ?? detail
    }

    /// What to do, with "same as last time" filled in (the server's `effectiveRequest`).
    static func wanted(_ input: SchedGroomInput, last: SchedGroomLastTime?) -> SchedGroomWanted {
        let previous = input.sameAsLastTime ? last : nil
        let services = SvcReportText.groomServices.filter { input.services.contains($0) || (previous?.services ?? []).contains($0) }
        return SchedGroomWanted(
            services: services,
            style: input.style ?? previous?.style,
            styleText: input.styleText.nonEmpty ?? (previous.flatMap { $0.styleText ?? $0.careStyle }),
            length: input.length.nonEmpty ?? (previous.flatMap { $0.length ?? $0.careTools })
        )
    }

    static func rows(_ wanted: SchedGroomWanted, areas: [String], note: String?) -> [(label: String, value: String)] {
        var rows: [(String, String)] = []
        let services = wanted.services ?? []
        if !services.isEmpty { rows.append((L("Services"), services.map { service($0) }.joined(separator: ", "))) }
        if let cut = cut(wanted.style, wanted.styleText) { rows.append((L("Cut"), cut)) }
        if let length = wanted.length?.nonEmpty { rows.append((L("Length"), length)) }
        if !areas.isEmpty { rows.append((L("Areas"), areas.map { area($0) }.joined(separator: ", "))) }
        if let note = note?.nonEmpty { rows.append((L("Note"), note)) }
        return rows.map { (label: $0.0, value: $0.1) }
    }

    static func extrasText(cents: Int?, extras: [String], currency: String?) -> String? {
        guard let cents, cents > 0 else { return nil }
        let amount = Money.format(cents, currency: currency)
        let which = extras.map { service($0) }.joined(separator: ", ")
        return which.isEmpty ? LF("Up to %@ in extras", amount) : LF("Up to %@ for %@", amount, which)
    }

    static func byline(_ request: SchedGroomRequest) -> String {
        let who = request.setBy?.side == "family" ? L("Set by the owner") : LF("Set by %@", request.setBy?.name ?? L("the team"))
        if let checkIn = request.checkIn {
            return "\(who) · \(LF("Changed at check-in by %@ at %@", checkIn.name ?? L("the team"), DateText.time(checkIn.at)))"
        }
        return who
    }

    static func lastTimeLine(_ last: SchedGroomLastTime) -> String {
        var input = SchedGroomInput()
        input.sameAsLastTime = true
        let wanted = wanted(input, last: last)
        return [(wanted.services ?? []).map { service($0) }.joined(separator: ", ").nonEmpty, cut(wanted.style, wanted.styleText), wanted.length?.nonEmpty]
            .compactMap { $0 }.joined(separator: " · ")
    }

    /// A refusal from the request's endpoints, in words.
    static func refusal(_ error: Error) -> String { errorText(schedAPIError(error)) }
}

// MARK: - The form

/// What to do ("same as last time" or services, cut, length), the areas, reference photos and a note;
/// then the extras the owner authorizes and when they come back for the pet.
struct SchedGroomRequestFields: View {
    @Binding var value: SchedGroomInput
    let lastTime: SchedGroomLastTime?
    let currency: String?
    var disabled = false

    @State private var uploading = false

    private var hasLast: Bool { lastTime?.exists ?? false }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            FormField(label: L("What should the groomer do?")) {
                // The web's mode cards: each with its icon; "same" can't be chosen before a first groom.
                FormChoices(options: [
                    OptionCard(true, title: L("Same as last time"), description: hasLast ? lastHint : nil, icon: "history",
                               unavailableReason: hasLast ? nil : L("No earlier groom yet — choose what they should do."), hue: .lavender),
                    OptionCard(false, title: L("Something different"), description: L("Choose the services, the cut and the length."), icon: "pen-line", hue: .lavender),
                ], selection: Binding(get: { value.sameAsLastTime && hasLast }, set: { same in
                    guard same != value.sameAsLastTime else { return }
                    if same && hasLast {
                        value.sameAsLastTime = true
                        value.services = []
                        value.style = nil
                        value.styleText = ""
                        value.length = ""
                    } else {
                        value.sameAsLastTime = false
                    }
                }))
                .disabled(disabled)
            }
            if value.sameAsLastTime && hasLast, let lastTime {
                FormNotice(title: lastHint, message: SchedGroomWords.lastTimeLine(lastTime).nonEmpty ?? L("Their usual cut"), icon: "history")
            } else {
                FormField(label: L("Services"), icon: "scissors", below: true) {
                    choices(SvcReportText.groomServices, selected: value.services, label: { SchedGroomWords.service($0) }) { value.services = $0 }
                }
                FormField(label: L("Style"), icon: "sparkles", below: true) {
                    // One style or none: a second tap on the chosen one clears it.
                    FormChoices(options: SvcReportText.styles.map { OptionCard($0, title: SchedGroomWords.style($0), icon: nil, hue: .lavender) },
                                selection: $value.style, allowsClear: true, minimum: 132)
                        .disabled(disabled)
                }
                PMTextField(L("Style details"), text: $value.styleText, prompt: L("e.g. round ears, leave the tail long"), optional: true, icon: "sparkles").disabled(disabled)
                PMTextField(L("Length"), text: $value.length, prompt: L("Blade number or cm, e.g. #7 or 2 cm"), optional: true, icon: "ruler").disabled(disabled)
            }
            FormField(label: L("Areas"), icon: "paw-print", below: true) {
                choices(SchedGroomWords.areas, selected: value.areas, label: { SchedGroomWords.area($0) }) { value.areas = $0 }
            }
            FormField(label: L("Reference photo"), icon: "camera", below: true) {
                FormPhotos(label: L("Reference photo"), items: value.photoUrls.map { FormPhotoItem(id: $0, url: $0) }, max: SchedGroomWords.photoLimit,
                           adding: uploading, disabled: disabled,
                           onAdd: { datas in Task { await upload(datas) } },
                           onRemove: { url in value.photoUrls.removeAll { $0 == url } },
                           onMove: { from, to in
                               guard let source = value.photoUrls.firstIndex(of: from), let target = value.photoUrls.firstIndex(of: to) else { return }
                               value.photoUrls.insert(value.photoUrls.remove(at: source), at: target)
                           })
            }
            PMTextField(L("Note"), text: $value.note, prompt: L("Anything else the groomer should know"), optional: true, multiline: true, icon: "notebook-pen").disabled(disabled)
            extrasFields
        }
    }

    private var lastHint: String {
        guard let at = lastTime?.at else { return L("Their usual cut") }
        return LF("Last time (%@)", DateText.date(at))
    }

    private var extrasFields: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) { Glyph("hand-coins", size: 16).foregroundStyle(Theme.blue); Text(L("Extras the owner authorizes")) }.font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Text(L("The groomer can add these without calling, up to this amount.")).font(Theme.captionFont).foregroundStyle(Theme.inkSoft)
            }
            MoneyField(label: L("Up to"), cents: $value.extrasUpToCents, optional: true, currency: currency, icon: "hand-coins").disabled(disabled)
            choices(SchedGroomWords.extras, selected: value.extras, label: { SchedGroomWords.service($0) }) { value.extras = $0 }
            TimeField(label: L("Pickup time"), value: Binding(get: { value.pickupTime ?? "" }, set: { value.pickupMinute = TimeField.minutes($0) }),
                      from: "07:00", to: "21:00", allowsEmpty: true, emptyTitle: L("No pickup time"), optional: true, icon: "clock-3")
                .disabled(disabled)
        }
    }

    /// Any of the options as checkbox cards, kept in the options' order.
    private func choices(_ options: [String], selected: [String], label: @escaping (String) -> String, set: @escaping ([String]) -> Void) -> some View {
        FormChoices(options: options.map { OptionCard($0, title: label($0), icon: nil, hue: .lavender) },
                    selection: Binding(get: { Set(selected) }, set: { chosen in set(options.filter { chosen.contains($0) }) }),
                    minimum: 132)
            .disabled(disabled)
    }

    /// One at a time, in the order chosen: each lands in the request as it is then.
    private func upload(_ datas: [Data]) async {
        uploading = true
        defer { uploading = false }
        for jpeg in datas {
            do {
                struct Uploaded: Decodable { let url: String }
                let result: Uploaded = try await ImageUpload.upload(jpeg, to: "/provider-groom-requests/photo")
                if value.photoUrls.count < SchedGroomWords.photoLimit { value.photoUrls.append(result.url) }
            } catch {
                Toast.error(L("The photo did not upload. Try again."))
            }
        }
    }
}

/// The request read back: the rows, the reference photos, the extras and pickup, who set it.
struct SchedGroomSummary: View {
    let rows: [(label: String, value: String)]
    let photoUrls: [String]
    let extras: String?
    let pickup: String?
    let byline: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(row.label).font(Theme.text(13, weight: .bold)).foregroundStyle(Theme.inkSoft).frame(width: 84, alignment: .leading)
                    Text(row.value).font(Theme.text(15)).foregroundStyle(Theme.inkStrong)
                    Spacer(minLength: 0)
                }
            }
            if !photoUrls.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(photoUrls, id: \.self) { url in
                        PhotoThumb(url: url, among: photoUrls, name: L("Reference photo")) {
                            PhotoPicture(url: url, fills: true).frame(width: 84, height: 84).background(Theme.surfaceMuted)
                                .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
                        }
                    }
                }
            }
            if extras != nil || pickup != nil {
                FlowLayout(spacing: 6) {
                    if let extras { Chip(text: extras, icon: "banknote") }
                    if let pickup { Chip(text: LF("Pick up at %@", pickup), icon: "clock-3") }
                }
            }
            if let byline { Text(byline).font(Theme.captionFont).foregroundStyle(Theme.inkSoft) }
        }
    }
}

// MARK: - The booking sheet's section

/// One request per pet on the booking. A pet with an earlier groom starts on "same as last time";
/// an untouched pet with no history stays empty and isn't sent.
struct SchedBookingGroomRequests: View {
    let pets: [(id: String, name: String)]
    @Binding var values: [String: SchedGroomInput]
    let familyOnApp: Bool

    var body: some View {
        FormBlock(question: .what, title: L("What the owner asked for"), hint: familyOnApp
                  ? L("The groomer sees it on the visit; the family sees it in their app and can change it until the pet arrives.")
                  : L("The groomer sees it on the visit. The family isn’t on PawMiaw: confirm it with them when the pet arrives."), systemImage: "scissors") {
            ForEach(pets, id: \.id) { pet in
                SchedBookingGroomPet(petId: pet.id, name: pets.count > 1 ? pet.name : nil, value: Binding(get: { values[pet.id] }, set: { values[pet.id] = $0 }))
            }
        }
    }

    /// The requests to send: the pets booked now, leaving out any left empty.
    static func payload(_ values: [String: SchedGroomInput], petIds: [String]) -> [[String: Any?]] {
        petIds.compactMap { id in
            guard let value = values[id], !value.isEmpty else { return nil }
            var body = value.body
            body["providerClientPetId"] = id
            return body
        }
    }
}

private struct SchedBookingGroomPet: View {
    let petId: String
    let name: String?
    @Binding var value: SchedGroomInput?
    @State private var care: SchedCareForGroom?
    @State private var loaded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let name { Text(name).font(Theme.text(15, weight: .heavy)).foregroundStyle(Theme.inkStrong) }
            if let current = value {
                SchedGroomRequestFields(value: Binding(get: { current }, set: { value = $0 }), lastTime: care?.lastGroom, currency: care?.currency)
            } else if !loaded {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .task(id: petId) {
            care = try? await API.get("/provider-client-pets/\(petId)/care")
            loaded = true
            // Start from the pet's history once it's known ("same as last time" when there is one).
            if value == nil { value = SchedGroomInput.empty(care?.lastGroom) }
        }
    }
}

// MARK: - The visit page

/// "Today's request": what the owner asked for, who set it, and the extras on the bill against what
/// they authorized (over warns, never blocks).
struct SchedGroomRequestCard: View {
    let appointmentId: String
    let petName: String
    let canEdit: Bool

    @State private var view: SchedGroomView?
    @State private var loading = true
    @State private var editing = false

    var body: some View {
        Group {
            if loading && view == nil {
                SectionCard(L("Today's request"), icon: "scissors", accent: Theme.blue) { LoadingState() }
            } else if let view, view.isGroom == true {
                card(view)
            }
        }
        .reloadsOnScope { await load() }
        .sheet(isPresented: $editing) {
            if let view { SchedGroomRequestSheet(view: view, petName: petName) { self.view = $0 } }
        }
    }

    private func card(_ view: SchedGroomView) -> some View {
        let mayEdit = canEdit && view.staffMayEdit == true
        let currency = view.extras?.currency
        return SectionCard(title: L("Today's request"), icon: "scissors", accent: Theme.blue) {
            if mayEdit && view.request != nil {
                PMButton(L("Edit"), systemImage: "pencil", variant: .outline, size: .header) { editing = true }
            }
        } content: {
          VStack(alignment: .leading, spacing: 12) {
            if let request = view.request, let wanted = view.wanted {
                SchedGroomSummary(
                    rows: SchedGroomWords.rows(wanted, areas: request.areas ?? [], note: request.note),
                    photoUrls: request.photoUrls ?? [],
                    extras: SchedGroomWords.extrasText(cents: request.extrasUpToCents, extras: request.extras ?? [], currency: currency),
                    pickup: request.pickupTime.flatMap { SchedHours.startMinutes($0) }.map { SchedDay.timeLabel($0) },
                    byline: SchedGroomWords.byline(request)
                )
                if let extras = view.extras {
                    if extras.status == "over" {
                        NoticeCard(tone: .problem, title: LF("Exceeds what the owner authorized by %@ — call before charging.", Money.format(extras.overByCents, currency: currency)))
                    } else if extras.status == "within" {
                        HStack(spacing: 6) {
                            Glyph("circle-check", size: 14)
                            Text(LF("Extras on the bill: %@ of %@ authorized", Money.format(extras.chargedCents, currency: currency), Money.format(extras.authorizedCents, currency: currency)))
                        }
                        .font(Theme.captionFont).foregroundStyle(Theme.inkSoft)
                    }
                }
            } else {
                Text(L("Nothing asked for yet")).font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
                if mayEdit {
                    PMButton(L("Add what the owner asked for"), systemImage: "plus", variant: .outline, size: .compact) { editing = true }
                }
            }
          }
          .padding(16)
        }
    }

    private func load() async {
        defer { loading = false }
        if let loaded: SchedGroomView = try? await API.get("/provider-appointments/\(appointmentId)/groom-request") { view = loaded }
    }
}

/// The request as a form, in a sheet of its own.
struct SchedGroomRequestSheet: View {
    let view: SchedGroomView
    let petName: String
    var onSaved: (SchedGroomView) -> Void = { _ in }

    @Environment(\.dismiss) private var dismiss
    @State private var draft = SchedGroomInput()
    @State private var original = SchedGroomInput()
    @State private var prepared = false
    @State private var working = false

    var body: some View {
        ProviderModal(title: L("What the owner asked for"), subtitle: petName, systemImage: "scissors", accent: .aqua, isDirty: prepared && draft != original, primaryTitle: L("Save"), isWorking: working) {
            save()
        } content: {
            if prepared {
                FormFlow {
                    FormBlock(question: .what, title: L("What the owner asked for"), systemImage: "scissors") {
                        SchedGroomRequestFields(value: $draft, lastTime: view.lastTime, currency: view.extras?.currency)
                    }
                }
            }
        }
        .onAppear {
            guard !prepared else { return }
            draft = SchedGroomInput.from(view.request, last: view.lastTime)
            original = draft
            prepared = true
        }
    }

    private func save() {
        guard !draft.isEmpty else {
            Toast.error(L("Say what they should do, or choose same as last time"))
            return
        }
        let body = draft.body
        working = true
        Task {
            defer { working = false }
            do {
                let saved: SchedGroomView = try await SchedAPI.send("PUT", "/provider-appointments/\(view.appointmentId)/groom-request", body: body)
                onSaved(saved)
                Toast.show(L("Saved"))
                announceDataChanged()
                dismiss()
            } catch {
                Toast.error(SchedGroomWords.refusal(error))
            }
        }
    }
}
