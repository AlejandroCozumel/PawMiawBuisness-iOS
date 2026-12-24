//
//  RecordsRecordSheet.swift
//  PawMiawNegocios
//
//  Add or edit a record (web provider-record-sheet.tsx): choose the client and
//  the pet, the kind of record, then write it — its title, the kind's own
//  fields, the date, who it is assigned to, the family's summary, a follow-up
//  date (the next dose for a vaccine or a dewormer), the details, photos and
//  PDFs (up to 6, 10 MB each, dragged into the order they upload in), and the
//  staff-only note. Someone who signs saves it signed; anyone else saves a
//  draft that waits for a signature. A signed record is changed only as a
//  correction its author signs in the same step ("Save and sign the
//  correction", `signCorrection`): every signed version stays and verifies,
//  and everyone reads the latest. Opened from another screen
//  (`init(context:)`), the client, pet, visit and type it hands in are
//  already chosen and their steps skipped.
//

import SwiftUI
import PhotosUI
import UniformTypeIdentifiers

/// A photo or a document picked on this device, waiting for the record to be saved.
struct RecordsPickedFile: Identifiable {
    let id = UUID()
    let name: String
    let mime: String
    let data: Data
    var preview: UIImage? = nil
}

/// What a new record starts from, handed in by the screen that asks (web provider-record-sheet.tsx
/// `fixedProviderClientId`, `fixedProviderClientPetId`, `linkedAppointmentId`, `fixedRecordType`,
/// `initialAssignedOrganizationMemberId`). A client and its pet together skip "Client + pet"; a type skips
/// "Record type"; the visit is saved with the record.
struct RecordsSheetContext: Hashable {
    var clientId: String? = nil
    var petId: String? = nil
    var appointmentId: String? = nil
    var kind: RecordsKind? = nil
    var assigneeId: String? = nil

    /// The web's record type key ("vaccination", "vet_visit"…), and the names other screens may use for one.
    static func kind(_ raw: String?) -> RecordsKind? {
        guard let key = raw?.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "-", with: "_").nonEmpty else { return nil }
        if let kind = RecordsKind(rawValue: key) { return kind }
        switch key {
        case "vaccine", "vaccines": return .vaccination
        case "visit", "consultation", "consult", "exam": return .vetVisit
        case "dewormer", "deworm": return .deworming
        case "medicine", "medicines", "prescription", "treatment": return .medication
        case "lab", "labs", "lab_results", "result": return .labResult
        case "weight", "weigh_in": return .weightCheck
        case "diagnoses", "problem": return .diagnosis
        case "allergies": return .allergy
        case "notes": return .note
        default: return nil
        }
    }
}

struct RecordsRecordSheet: View {
    let record: RecordsRecord?
    let members: [RecordsMember]
    let access: RecordsAccess
    var onSaved: ((RecordsRecord) -> Void)? = nil
    /// The visit a new record is written at (saved with it).
    private let linkedAppointmentId: String?
    /// The client and the pet were handed in: "Client + pet" is skipped.
    private let fixedContext: Bool
    /// The kind was handed in: "Record type" is skipped.
    private let fixedType: Bool
    private let initialClientId: String
    /// What the kind's fields read when the sheet opened, and the assignee: a signed record saved
    /// with none of it changed is not a correction (nothing is sent).
    private let initialValues: [String: String]
    private let initialAssignee: String

    private enum Step: Int { case selection, type, details }

    /// Images and PDFs, up to 6 files of 10 MB each.
    private static let maxFiles = 6
    private static let maxBytes = 10 * 1024 * 1024
    private static let allowedMimes: Set<String> = ["image/jpeg", "image/png", "image/webp", "image/gif", "image/heic", "application/pdf"]

    @Environment(\.dismiss) private var dismiss
    @StateObject private var form = FormState()

    @State private var step: Step { didSet { if step != oldValue { stepShownAt = Date() } } }
    @State private var stepShownAt = Date.distantPast
    @State private var clientId: String
    @State private var petId: String
    @State private var client: RecordsClient?
    @State private var kind: RecordsKind
    @State private var title: String
    @State private var summary: String
    @State private var details: String
    @State private var internalNote: String
    @State private var values: [String: String]
    @State private var eventDate: Date?
    @State private var followUpDate: Date?
    @State private var assignee: String
    @State private var newFiles: [RecordsPickedFile] = []
    @State private var removedSaved: Set<String> = []
    @State private var saving = false

    @State private var photoItems: [PhotosPickerItem] = []
    @State private var importing = false
    /// The picked file being dragged into a new place.

    init(record: RecordsRecord?, members: [RecordsMember], access: RecordsAccess, onSaved: ((RecordsRecord) -> Void)? = nil) {
        self.init(record: record, context: RecordsSheetContext(), members: members, access: access, onSaved: onSaved)
    }

    /// A new record with what the asking screen knows already chosen.
    init(context: RecordsSheetContext, members: [RecordsMember], access: RecordsAccess, onSaved: ((RecordsRecord) -> Void)? = nil) {
        self.init(record: nil, context: context, members: members, access: access, onSaved: onSaved)
    }

    private init(record: RecordsRecord?, context: RecordsSheetContext, members: [RecordsMember], access: RecordsAccess, onSaved: ((RecordsRecord) -> Void)?) {
        self.record = record
        self.members = members
        self.access = access
        self.onSaved = onSaved
        let handedClient = record == nil ? context.clientId?.nonEmpty : nil
        let handedPet = record == nil ? context.petId?.nonEmpty : nil
        linkedAppointmentId = record == nil ? context.appointmentId?.nonEmpty : nil
        fixedContext = handedClient != nil && handedPet != nil
        fixedType = record == nil && context.kind != nil
        initialClientId = record?.providerClientId ?? handedClient ?? ""
        let kind = record?.kind ?? context.kind ?? .vetVisit
        var values: [String: String] = [:]
        for field in kind.fields {
            if let saved = record?.payload?[field.key], !saved.isNull {
                switch saved {
                case .number(let number):
                    // Typed back as written, never with the locale's grouping ("1,500" would read as 1.5).
                    values[field.key] = number == number.rounded() && abs(number) < 1e15 ? String(Int(number)) : String(number)
                case .bool(let flag):
                    values[field.key] = flag ? "true" : "false"
                default:
                    values[field.key] = saved.string ?? ""
                }
            } else {
                values[field.key] = kind.defaultValue(field.key)
            }
        }
        let current = members.first { $0.isCurrentMember == true }?.id
        let firstStep: Step = record != nil ? .details : (handedClient != nil && handedPet != nil) ? (context.kind != nil ? .details : .type) : .selection
        _step = State(initialValue: firstStep)
        _clientId = State(initialValue: record?.providerClientId ?? handedClient ?? "")
        _petId = State(initialValue: record?.providerClientPetId ?? handedPet ?? "")
        _client = State(initialValue: nil)
        _kind = State(initialValue: kind)
        _title = State(initialValue: record?.title ?? "")
        _summary = State(initialValue: record?.summary ?? "")
        _details = State(initialValue: record?.details ?? "")
        _internalNote = State(initialValue: record?.internalNote ?? "")
        _values = State(initialValue: values)
        initialValues = values
        _eventDate = State(initialValue: DateText.parse(record?.eventAt) ?? Date())
        _followUpDate = State(initialValue: DateText.parse(record?.followUpAt))
        // Someone who works alone is the one responsible; without "anyone", it is the reader.
        let handedAssignee = context.assigneeId.flatMap { id in members.contains { $0.id == id } ? id : nil }
        let initialAssignee = record?.assignedMember?.id ?? handedAssignee ?? (access.assignAnyone ? (members.count == 1 ? current : nil) : current) ?? ""
        _assignee = State(initialValue: initialAssignee)
        self.initialAssignee = initialAssignee
    }

    private var isEditing: Bool { record != nil }
    /// A signed record: saving it is a correction its author signs now.
    private var isCorrection: Bool { record?.isSigned == true }
    private var currentMember: RecordsMember? { members.first { $0.isCurrentMember == true } }
    private var stepOrder: [Step] {
        if isEditing { return [.details] }
        return (fixedContext ? [] : [.selection]) + (fixedType ? [] : [.type]) + [.details]
    }
    private var initialStep: Step { stepOrder.first ?? .details }
    private var previousStep: Step? {
        guard let index = stepOrder.firstIndex(of: step), index > 0 else { return nil }
        return stepOrder[index - 1]
    }
    private var chosenPet: RecordsClientPet? { client?.pets?.first { $0.id == petId } }

    private var isDirty: Bool {
        if !newFiles.isEmpty || !removedSaved.isEmpty { return true }
        if record != nil { return hasChanges }
        return clientId != initialClientId || step != initialStep || !title.isEmpty
            || !summary.isEmpty || !details.isEmpty || !internalNote.isEmpty
    }

    private var primaryTitle: String {
        switch step {
        case .selection, .type: L("Continue")
        case .details: isCorrection ? L("Save and sign the correction") : isEditing ? L("Save record") : L("Add record")
        }
    }

    /// Anything at all changed since the sheet opened (the written parts, the kind's fields, the
    /// days, the assignee, the files).
    private var hasChanges: Bool {
        guard let record else { return true }
        if !newFiles.isEmpty || !removedSaved.isEmpty { return true }
        func differs(_ now: String, _ saved: String?) -> Bool { now.nonEmpty != saved.nonEmpty }
        if differs(title, record.title) || differs(summary, record.summary) || differs(details, record.details) || differs(internalNote, record.internalNote) { return true }
        if values.mapValues({ $0.trimmingCharacters(in: .whitespaces) }) != initialValues.mapValues({ $0.trimmingCharacters(in: .whitespaces) }) { return true }
        if assignee != initialAssignee { return true }
        let calendar = DateText.calendar
        func day(_ date: Date?) -> Date? { date.map { calendar.startOfDay(for: $0) } }
        if day(eventDate) != day(DateText.parse(record.eventAt)) { return true }
        if day(followUpDate) != day(DateText.parse(record.followUpAt)) { return true }
        return false
    }

    var body: some View {
        ProviderModal(
            title: isEditing ? L("Edit record") : L("Add record"),
            subtitle: isEditing
                ? (isCorrection ? L("Change what is needed. You sign the correction, and every signed version stays.") : L("Change what is needed. It stays a draft until it is signed."))
                : L("Choose the pet, the kind of record, and write it down."),
            systemImage: "file-text",
            accent: .aqua,
            isDirty: isDirty,
            form: form,
            primaryTitle: primaryTitle,
            isWorking: saving,
            steps: stepOrder.count > 1 ? ModalSteps(stepOrder.map(stepLabel), icons: stepOrder.map(stepIcon), current: stepOrder.firstIndex(of: step) ?? 0) : nil,
            onBack: previousStep.map { previous in { step = previous } },
            primaryIcon: step == .details ? (isCorrection ? "badge-check" : "file-text") : nil,
            primaryNote: step == .details && isCorrection
                ? (record?.onPawMiaw == true ? L("Your signature goes on the new version, and the family sees what changed.") : L("Your signature goes on the new version."))
                : nil,
            onPrimary: primary
        ) {
            ContextPills(
                client: client?.ownerName ?? record?.clientName,
                linked: client.map { $0.householdId?.nonEmpty != nil } ?? record.map { $0.onPawMiaw },
                pets: [chosenPet?.petName ?? record?.petName].compactMap { $0?.nonEmpty }
            ) {
                if step == .details { recordsTypeChip(kind) }
            }
            switch step {
            case .selection: selectionStep
            case .type: typeStep
            case .details: detailsStep
            }
        }
        .environment(\.timeZone, Workspace.shared.timeZone)
        .presentationDetents([.large])
        .task {
            // A client handed in by id is read once (its name and pets); with one pet, that pet.
            guard record == nil, client == nil, !clientId.isEmpty else { return }
            guard let loaded = try? await RecordsAPI.client(clientId), loaded.id == clientId else { return }
            client = loaded
            if petId.isEmpty, loaded.activePets.count == 1 { petId = loaded.activePets[0].id }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.pdf, .jpeg, .png, .heic, .gif, .webP], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): addFiles(urls)
            case .failure(let error): Toast.error(error)
            }
        }
    }

    // MARK: Steps

    private func stepIcon(_ step: Step) -> String {
        switch step {
        case .selection: "user-round"
        case .type: "clipboard-list"
        case .details: "file-text"
        }
    }

    private func stepLabel(_ step: Step) -> String {
        switch step {
        case .selection: L("Client + pet")
        case .type: L("Record type")
        case .details: L("Record@one")
        }
    }

    // MARK: Client and pet

    /// The one client-and-pet picker (search from 2 letters, 20 at a time, the chosen one on top);
    /// a vet who sees only their own clients searches only those. Each pet shows its chip.
    private var selectionStep: some View {
        ClientPetPicker(
            client: Binding(get: { client.map { RecordsClientBridge.picked($0) } }, set: { picked in
                client = picked.map { RecordsClientBridge.records($0) }
                clientId = picked?.id ?? ""
            }),
            petIds: Binding(get: { petId.isEmpty ? [] : [petId] }, set: { petId = $0.first ?? "" }),
            pets: .one,
            petRequired: true,
            key: "client",
            petKey: "pet",
            form: form,
            assignedMemberId: access.assignAnyone ? nil : currentMember?.id,
            petNote: { pet in pet.microchipNumber?.nonEmpty.map { (text: LF("Chip %@", $0), disabled: false) } }
        )
    }

    // MARK: Kind

    private var typeStep: some View {
        FormFlow {
            FormBlock(question: .what, title: L("Choose record type"), hint: L("Pick the kind of provider-side medical history entry you want to save.")) {
                // The web's option cards: each kind with its icon.
                OptionCards(options: RecordsKind.allCases.map {
                    OptionCard($0, title: $0.formLabel, description: $0.summaryText, icon: $0.systemImage, hue: FormQuestion.what.hue)
                }, selection: Binding(get: { kind }, set: { choose($0) }))
            }
        }
    }

    private func choose(_ next: RecordsKind) {
        if next != kind {
            kind = next
            var fresh: [String: String] = [:]
            for field in next.fields { fresh[field.key] = next.defaultValue(field.key) }
            if let nameKey = next.titleNamesField, let typed = title.nonEmpty { fresh[nameKey] = typed }
            values = fresh
        }
        // A short beat on the chosen card before the record slides in, as the web's confirm blink.
        Task { try? await Task.sleep(for: .milliseconds(220)); step = .details }
    }

    // MARK: The record

    private var titleBinding: Binding<String> {
        Binding(get: { title }, set: { next in
            // The name field follows the title until it's typed apart from it.
            if let nameKey = kind.titleNamesField {
                let current = values[nameKey] ?? ""
                if current.isEmpty || current == title { values[nameKey] = next }
            }
            title = next
        })
    }

    private func value(_ key: String) -> Binding<String> {
        Binding(get: { values[key] ?? "" }, set: { values[key] = $0; form.clear("field.\(key)") })
    }

    private func dayValue(_ key: String) -> Binding<Date?> {
        Binding(get: { DateText.parse(values[key]) }, set: { values[key] = $0.map { DateText.dayKey($0) } ?? ""; form.clear("field.\(key)") })
    }

    private var detailsStep: some View {
        FormFlow {
            PMTextField(L("Title"), text: titleBinding, key: "title", form: form, prompt: LF("e.g. %@", kind.titlePlaceholder), required: true, icon: "pen-line")

            let fields = kind.fields.filter { $0.isShown(values) }
            if !fields.isEmpty {
                FormBlock(question: .health, title: LF("%@ details", RecordsText.isSpanish ? kind.formLabel.lowercased() : kind.formLabel), systemImage: kind.systemImage) {
                    FormGrid {
                        ForEach(fields) { field in fieldView(field) }
                    }
                }
            }

            FormGrid {
                OptionalDateField(
                    label: kind.eventDateLabel, date: $eventDate, placeholder: L("Choose a day"),
                    max: Date(), key: "eventDate", form: form, optional: false, required: true, icon: "calendar-days"
                )
                assigneeField
            }

            PMTextField(kind == .vetVisit ? L("Owner summary") : L("Summary"), text: $summary, key: "summary", form: form,
                        prompt: kind == .vetVisit ? L("Short recap the owner can understand quickly") : L("Quick clinical summary"),
                        multiline: true, icon: "align-left")

            VStack(alignment: .leading, spacing: 8) {
                OptionalDateField(
                    label: kind.hasNextDose ? L("Next dose") : L("Follow-up date"), date: $followUpDate,
                    placeholder: kind.hasNextDose ? L("Add the next dose") : L("Add follow-up"),
                    min: DateText.calendar.startOfDay(for: Date()), key: "followUpDate", form: form, optional: false, icon: "calendar-clock"
                )
                if kind.hasNextDose {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            nextDosePick(L("In 3 weeks"), .weekOfYear, 3)
                            nextDosePick(L("In 1 month"), .month, 1)
                            nextDosePick(L("In 3 months"), .month, 3)
                            nextDosePick(L("In 1 year"), .year, 1)
                        }
                    }
                    Text(L("A family on PawMiaw gets a reminder a week before.")).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                }
            }

            PMTextField(L("Details"), text: $details, key: "details", form: form,
                        prompt: kind == .vetVisit ? L("Owner-facing visit details, what happened today, and anything useful to remember.") : L("Clinical notes, observations, medication details, or anything the team should remember."),
                        multiline: true, icon: "align-left")

            FormBlock(question: .notes, title: L("Attachments"), hint: L("Images and PDFs that belong to this record, up to 10 MB each with a maximum of 6 files."), systemImage: "paperclip") {
                attachments
            }

            FormBlock(question: .notes, title: L("Internal"), hint: L("Staff-only context. This note stays separate from the owner-facing record."), systemImage: "lock") {
                PMTextField(L("Internal note"), text: $internalNote, key: "internalNote", form: form,
                            prompt: L("Private clinical context, follow-up rationale, or anything the team should keep internal."),
                            multiline: true, icon: "lock")
            }
        }
    }

    @ViewBuilder
    private func fieldView(_ field: RecordsField) -> some View {
        let required = field.isRequired(values)
        let key = "field.\(field.key)"
        switch field.input {
        case .text:
            PMTextField(L(field.label), text: value(field.key), key: key, form: form, prompt: L(field.placeholder), hint: field.helper.map { L($0) }, required: required, icon: "pen-line")
        case .number:
            PMTextField(L(field.label), text: value(field.key), key: key, form: form, prompt: L(field.placeholder), hint: field.helper.map { L($0) }, keyboard: .decimalPad, required: required, icon: "pen-line")
        case .date:
            OptionalDateField(label: L(field.label), date: dayValue(field.key), placeholder: L(field.placeholder), key: key, form: form, hint: field.helper.map { L($0) }, optional: false, required: required, icon: "calendar-days")
        case .select:
            MenuField(
                label: L(field.label),
                options: Self.menuOptions(field),
                selection: value(field.key),
                key: key,
                form: form,
                required: required,
                icon: "list-checks",
                hint: field.helper.map { L($0) }
            )
        }
    }

    /// A choice's options, its placeholder first (nothing chosen).
    private static func menuOptions(_ field: RecordsField) -> [(value: String, title: String)] {
        var options: [(value: String, title: String)] = [(value: "", title: L(field.placeholder))]
        for option in field.options { options.append((value: option.value, title: L(option.label))) }
        return options
    }

    private var assigneeOptions: [(value: String, title: String)] {
        var options: [(value: String, title: String)] = [(value: "", title: L("Choose assignee"))]
        // `label` already says "(tú)" for the reader; adding it again read "Ana (tú) (tú)".
        for member in members { options.append((value: member.id, title: member.label)) }
        return options
    }

    private func nextDosePick(_ label: String, _ unit: Calendar.Component, _ amount: Int) -> some View {
        Button {
            let base = eventDate ?? Date()
            followUpDate = DateText.calendar.date(byAdding: unit, value: amount, to: base)
            form.clear("followUpDate")
        } label: {
            Text(label)
                .font(Theme.text(13, weight: .bold))
                .foregroundStyle(Theme.inkStrong)
                .padding(.horizontal, 12)
                .frame(height: 32)
                .overlay(Capsule().stroke(Theme.borderSoft, lineWidth: Theme.borderWidth))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var assigneeField: some View {
        if access.assignAnyone && !members.isEmpty {
            MenuField(
                label: L("Assignee"),
                options: assigneeOptions,
                selection: Binding(get: { assignee }, set: { assignee = $0; form.clear("assignee") }),
                key: "assignee",
                form: form,
                required: true,
                icon: "user-round"
            )
        } else {
            FormField(label: L("Assignee"), key: "assignee", form: form, required: true, icon: "user-round", below: true) {
                Text(currentMember?.label ?? L("You"))
                    .font(Theme.text(15, weight: .semibold))
                    .foregroundStyle(Theme.inkStrong)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 48)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.fieldRadius, style: .continuous))
            }
        }
    }

    // MARK: Files

    private var savedFiles: [RecordsAttachment] { record?.files ?? [] }
    private var usedSlots: Int { savedFiles.filter { !removedSaved.contains($0.id) }.count + newFiles.count }

    private var attachments: some View {
        let removedCount = savedFiles.filter { removedSaved.contains($0.id) }.count
        let limits = "\(L("Images and PDFs")) · \(LF("up to %@ each", "10 MB"))"
        return VStack(alignment: .leading, spacing: 10) {
            // The form kit's gallery: saved files (× marks one to go, ↶ keeps it), then the new ones in
            // their upload order (a long-press drag moves one), then the add tile and "Choose files".
            FormPhotos(label: L("Files"), items: attachmentItems, max: Self.maxFiles + removedCount, disabled: saving,
                       onPick: { items in Task { await addPhotos(items) } },
                       onRemove: { id in removeAttachment(id) },
                       onMove: { from, to in moveAttachment(from, to) },
                       face: { item in attachmentFace(item.id) },
                       extra: {
                           if Self.maxFiles - usedSlots > 0 {
                               PMButton(L("Choose files"), systemImage: "file-plus", variant: .outline, size: .compact) { importing = true }
                                   .disabled(saving)
                           }
                       })
            Text(newFiles.count > 1 ? L("Drag to change the order.") : limits)
                .font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
        }
    }

    /// Saved files ("s:…") and new ones ("n:…") as the gallery's items.
    private var attachmentItems: [FormPhotoItem] {
        let saved = savedFiles.map { file in
            let removed = removedSaved.contains(file.id)
            return FormPhotoItem(id: "s:\(file.id)", dimmed: removed, caption: removed ? L("Removed on save") : file.fileName,
                                 removeIcon: removed ? "undo-2" : "x",
                                 removeLabel: removed ? LF("Keep %@", file.fileName) : LF("Remove %@@file", file.fileName))
        }
        let fresh = newFiles.enumerated().map { index, file in
            FormPhotoItem(id: "n:\(file.id.uuidString)", image: file.preview, caption: file.name, place: newFiles.count > 1 ? index + 1 : nil,
                          removeLabel: LF("Remove %@@file", file.name))
        }
        return saved + fresh
    }

    @ViewBuilder
    private func attachmentFace(_ id: String) -> some View {
        if id.hasPrefix("s:"), let saved = savedFiles.first(where: { "s:\($0.id)" == id }) {
            if saved.isImage { RecordsAuthImage(url: saved.url) } else { docFace(saved.fileName) }
        } else if let file = newFiles.first(where: { "n:\($0.id.uuidString)" == id }) {
            if let preview = file.preview { Image(uiImage: preview).resizable().scaledToFill() } else { docFace(file.name) }
        }
    }

    private func removeAttachment(_ id: String) {
        if id.hasPrefix("s:") {
            let saved = String(id.dropFirst(2))
            if removedSaved.contains(saved) { removedSaved.remove(saved) } else { removedSaved.insert(saved) }
        } else {
            newFiles.removeAll { "n:\($0.id.uuidString)" == id }
        }
    }

    /// A new file dragged onto another new one takes its place.
    private func moveAttachment(_ from: String, _ to: String) {
        guard let source = newFiles.firstIndex(where: { "n:\($0.id.uuidString)" == from }),
              let target = newFiles.firstIndex(where: { "n:\($0.id.uuidString)" == to }) else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            newFiles.move(fromOffsets: IndexSet(integer: source), toOffset: target > source ? target + 1 : target)
        }
    }

    private func docFace(_ name: String) -> some View {
        let ext: String = {
            guard let dot = name.lastIndex(of: ".") else { return "" }
            return String(name[name.index(after: dot)...].prefix(4)).uppercased()
        }()
        return VStack(spacing: 4) {
            Glyph("file-text", size: 24).foregroundStyle(Theme.inkStrong)
            Text(ext.isEmpty ? L("File") : ext).font(.brandText(10, weight: .heavy)).foregroundStyle(Theme.inkStrong)
                .padding(.horizontal, 6).padding(.vertical, 2).background(Theme.surface, in: Capsule())
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.wash(Theme.pink, 16))
    }

    private func addPhotos(_ items: [PhotosPickerItem]) async {
        var problems: [String] = []
        for (offset, item) in items.enumerated() {
            guard usedSlots < Self.maxFiles else {
                problems.append(LF("Only %d fit: %d were left out.", Self.maxFiles, items.count - offset))
                break
            }
            guard let data = try? await item.loadTransferable(type: Data.self) else {
                problems.append(LF("%@ couldn’t be prepared.", L("Photo")))
                continue
            }
            let type = item.supportedContentTypes.first { $0.conforms(to: .image) } ?? .jpeg
            let mime = type.preferredMIMEType ?? "image/jpeg"
            let ext = type.preferredFilenameExtension ?? "jpg"
            let name = "\(L("Photo"))-\(newFiles.count + 1).\(ext)"
            guard Self.allowedMimes.contains(mime) else {
                problems.append(LF("%@ isn’t a supported file.", name))
                continue
            }
            guard data.count <= Self.maxBytes else {
                problems.append(LF("%@ is over %@.", name, "10 MB"))
                continue
            }
            newFiles.append(RecordsPickedFile(name: name, mime: mime, data: data, preview: UIImage(data: data)))
        }
        photoItems = []
        if let first = problems.first { Toast.error(first) }
    }

    private func addFiles(_ urls: [URL]) {
        var problems: [String] = []
        for (offset, url) in urls.enumerated() {
            guard usedSlots < Self.maxFiles else {
                problems.append(LF("Only %d fit: %d were left out.", Self.maxFiles, urls.count - offset))
                break
            }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let name = url.lastPathComponent
            let type = UTType(filenameExtension: url.pathExtension)
            let mime = type?.preferredMIMEType ?? "application/octet-stream"
            guard Self.allowedMimes.contains(mime) else {
                problems.append(LF("%@ isn’t a supported file.", name))
                continue
            }
            guard let data = try? Data(contentsOf: url) else {
                problems.append(LF("%@ couldn’t be prepared.", name))
                continue
            }
            guard data.count <= Self.maxBytes else {
                problems.append(LF("%@ is over %@.", name, "10 MB"))
                continue
            }
            newFiles.append(RecordsPickedFile(name: name, mime: mime, data: data, preview: mime.hasPrefix("image/") ? UIImage(data: data) : nil))
        }
        if let first = problems.first { Toast.error(first) }
    }

    // MARK: Saving

    private func primary() {
        switch step {
        case .selection:
            guard checkSelection() else { return }
            step = .type
        case .type:
            step = .details
        case .details:
            // A tap meant for the step before (choosing a type moves on by itself) doesn't save.
            guard Date().timeIntervalSince(stepShownAt) > 0.7 else { return }
            save()
        }
    }

    private func checkSelection() -> Bool {
        form.check([
            ("client", clientId.isEmpty ? L("Choose the client first.") : nil),
            ("pet", petId.isEmpty ? L("Choose the pet first.") : nil),
        ])
    }

    /// Noon of that day on the business's clock (a record saved with only its day).
    private func noon(_ date: Date) -> String {
        let calendar = DateText.calendar
        let start = calendar.startOfDay(for: date)
        return DateText.iso(calendar.date(byAdding: .hour, value: 12, to: start) ?? date)
    }

    private func save() {
        if clientId.isEmpty || petId.isEmpty {
            if !isEditing && stepOrder.contains(.selection) { step = .selection }
            _ = checkSelection()
            return
        }
        let calendar = DateText.calendar
        let today = calendar.startOfDay(for: Date())
        var rules: [(String, String?)] = [("title", title.nonEmpty == nil ? L("Title is required.") : nil)]
        for field in kind.fields where field.isShown(values) {
            let text = values[field.key]?.trimmingCharacters(in: .whitespaces) ?? ""
            var message: String?
            if field.isRequired(values) && text.isEmpty {
                message = field.key == "weight_kg" ? L("Weight is required for a weight check.") : LF("%@ is required.", L(field.label))
            }
            rules.append(("field.\(field.key)", message))
        }
        let eventMessage: String? = {
            guard let eventDate else { return LF("%@ is required.", kind.eventDateLabel) }
            return calendar.startOfDay(for: eventDate) > today ? LF("%@ cannot be in the future.", kind.eventDateLabel) : nil
        }()
        rules.append(("eventDate", eventMessage))
        rules.append(("assignee", access.assignAnyone && !members.isEmpty && assignee.isEmpty ? L("Assignee is required.") : nil))
        // A correction may leave a next date that has passed as it was signed; only a new one must be ahead.
        let keptPastFollowUp = isCorrection && followUpDate.map { calendar.isDate($0, inSameDayAs: DateText.parse(record?.followUpAt) ?? .distantPast) } == true
        if let followUpDate, calendar.startOfDay(for: followUpDate) < today, !keptPastFollowUp {
            rules.append(("followUpDate", L("Follow-up date cannot be in the past.")))
        }
        guard form.check(rules), let eventDate else { return }
        // A signed record saved as it was: no correction to sign.
        if isCorrection && !hasChanges {
            dismiss()
            return
        }

        // Saved fields this kind doesn't ask for stay as they were.
        var payload: [String: Any?] = [:]
        if let saved = record?.payload {
            let known = Set(kind.fields.map(\.key))
            for (key, entry) in saved where !known.contains(key) { payload.updateValue(recordsPlainValue(entry), forKey: key) }
        }
        for field in kind.fields where field.isShown(values) {
            let text = values[field.key]?.trimmingCharacters(in: .whitespaces) ?? ""
            guard !text.isEmpty else { continue }
            // A correction says only what was changed: a field the signed record never had, still at
            // the form's default, stays out (else it would read as a change the family is told about).
            if isCorrection, record?.payload?[field.key].map({ $0.isNull }) ?? true, text == kind.defaultValue(field.key) { continue }
            if field.input == .number, let number = Double(text.replacingOccurrences(of: ",", with: ".")), number.isFinite {
                payload[field.key] = number
            } else {
                payload[field.key] = text
            }
        }

        var body: [String: Any?] = [
            "providerClientId": clientId,
            "providerClientPetId": petId,
            "recordType": kind.rawValue,
            "title": title.trimmingCharacters(in: .whitespacesAndNewlines),
            "summary": summary.nonEmpty,
            "details": details.nonEmpty,
            "internalNote": internalNote.nonEmpty,
            "payload": payload.isEmpty ? nil : payload,
            "eventAt": noon(eventDate),
            "eventDate": DateText.dayKey(eventDate),
            "followUpAt": followUpDate.map { noon($0) },
            "followUpDate": followUpDate.map { DateText.dayKey($0) },
        ]
        let assigneeId = access.assignAnyone ? assignee.nonEmpty : (record?.assignedMember?.id ?? currentMember?.id)
        if let assigneeId { body["assignedOrganizationMemberId"] = assigneeId }
        if let record {
            if let appointment = record.appointmentId?.nonEmpty { body["appointmentId"] = appointment }
            if let revision = record.revision { body["expectedRevision"] = revision }
            // A signed record changes only as a new version its author signs in the same step; a
            // change to the staff-only note, the assignee or the files alone signs nothing.
            if record.isSigned { body["signCorrection"] = true }
        } else {
            // Written at a visit when one was handed in; otherwise none.
            body.updateValue(linkedAppointmentId, forKey: "appointmentId")
        }

        saving = true
        Task {
            defer { saving = false }
            var saved: RecordsRecord
            do {
                if let record {
                    saved = try await API.patch("/provider-records/\(record.id)", body: body)
                } else {
                    saved = try await API.post("/provider-records", body: body)
                }
            } catch {
                let known = [
                    "title": "title", "summary": "summary", "details": "details", "internalNote": "internalNote",
                    "eventAt": "eventDate", "eventDate": "eventDate", "followUpAt": "followUpDate", "followUpDate": "followUpDate",
                    "assignedOrganizationMemberId": "assignee", "providerClientId": "client", "providerClientPetId": "pet",
                ]
                if form.apply(error, known: known), !isEditing, stepOrder.contains(.selection), form.error("client") != nil || form.error("pet") != nil {
                    step = .selection
                }
                return
            }

            // Files after the record: removed ones first, then the new ones in the order they were arranged.
            do {
                for id in removedSaved {
                    try await API.send("DELETE", "/provider-records/\(saved.id)/attachments/\(id)")
                }
                for file in newFiles {
                    let _: RecordsAttachment = try await API.upload("/provider-records/\(saved.id)/attachments", fileName: file.name, mimeType: file.mime, fileData: file.data)
                }
                if !removedSaved.isEmpty || !newFiles.isEmpty, let fresh = try? await RecordsAPI.record(saved.id) { saved = fresh }
            } catch {
                // The record is saved: saving again would write it twice. Say so, and close.
                Toast.error("\(L("Saved, but a file could not be added. Open the record to try again.")) \(errorText(error))")
                announceDataChanged()
                onSaved?(saved)
                dismiss()
                return
            }

            if let record, record.isSigned {
                let corrected = (saved.signedVersion ?? 0) > (record.signedVersion ?? 0)
                Toast.show(corrected ? LF("Correction signed: version %d.", saved.signedVersion ?? 2) : L("Record updated."))
            } else if isEditing {
                Toast.show(L("Record updated."))
            } else {
                Toast.show(saved.isDraft ? L("Saved as a draft. It waits for a signature.") : L("Record created."))
            }
            announceDataChanged()
            onSaved?(saved)
            dismiss()
        }
    }
}

/// The shared picker's client as the record sheet's, and back.
private enum RecordsClientBridge {
    static func picked(_ c: RecordsClient) -> PickedClient {
        PickedClient(id: c.id, ownerName: c.ownerName, ownerEmail: c.ownerEmail, ownerPhone: c.ownerPhone, householdId: c.householdId,
                     photoUrl: c.photoUrl, status: c.status,
                     pets: (c.pets ?? []).map { PickedPet(id: $0.id, petName: $0.petName, petSpecies: $0.petSpecies, petBreed: $0.petBreed, photoUrl: $0.photoUrl, status: $0.status, microchipNumber: $0.microchipNumber) },
                     petCount: c.petCount)
    }

    static func records(_ c: PickedClient) -> RecordsClient {
        RecordsClient(id: c.id, ownerName: c.ownerName, ownerEmail: c.ownerEmail, ownerPhone: c.ownerPhone, householdId: c.householdId,
                      photoUrl: c.photoUrl, petCount: c.petCount,
                      pets: (c.pets ?? []).map { RecordsClientPet(id: $0.id, petName: $0.petName, petSpecies: $0.petSpecies, petBreed: $0.petBreed, photoUrl: $0.photoUrl, microchipNumber: $0.microchipNumber, status: $0.status) },
                      status: c.status)
    }
}
