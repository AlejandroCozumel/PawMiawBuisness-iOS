//
//  HomeWelcome.swift
//  PawMiawNegocios
//
//  The welcome for someone invited to the workspace (web
//  member-onboarding/, backend docs/member-onboarding.md): a hello from the
//  business and who invited them, their steps by role — you (name as it
//  prints, photo, phone), language and alerts, where and how you work, the
//  signature adopted once, the credentials — and a done page that says what
//  was left for later. Its pages are the drawers' (`ProviderModal` as a page): the
//  steps as thin bars and one big button. Never a wall: "Más tarde" closes it and
//  Home offers it back as reminders. Server: `/provider-member-onboarding`.
//

import SwiftUI
import PhotosUI

// MARK: - The state (GET /provider-member-onboarding)

struct HomeWelcomeState: Decodable {
    struct Step: Decodable, Hashable { let id: String; let done: Bool?; let skipped: Bool? }
    struct Welcome: Decodable {
        let businessName: String?
        let logoUrl: String?
        let categories: [String]?
        let country: String?
        let invitedByName: String?
        let role: String?
    }
    struct Profile: Decodable {
        let displayName: String?
        let accountName: String?
        let professionalTitle: String?
        let email: String?
        let phone: String?
        let photoUrl: String?
    }
    struct Preferences: Decodable { let language: String?; let languageChosen: Bool? }
    struct Place: Decodable, Identifiable { let id: String; let name: String?; let isPrimary: Bool? }
    struct Work: Decodable {
        let role: String?
        let permissions: [String]?
        let locations: [Place]?
        let everyLocation: Bool?
        let locationCount: Int?
    }
    struct Adoption: Decodable { let termsVersion: String?; let acceptedAt: String?; let current: Bool? }
    struct Signature: Decodable {
        let needed: Bool?
        let saved: SignatureMark?
        let adoption: Adoption?
        let adopted: Bool?
    }
    struct Credential: Decodable, Identifiable {
        struct Label: Decodable { let es: String?; let en: String? }
        let id: String
        let type: String
        let label: Label?
        let number: String?
        let region: String?
        let issuer: String?
        let title: String?
        let expiresOn: String?
        let status: String?
        let verified: Bool?
        let registryCheckedAt: String?
    }
    struct Credentials: Decodable {
        let kind: String?
        let country: String?
        let required: String?
        let offered: [String]?
        let businessAddress: String?
        let canPrescribe: Bool?
        let items: [Credential]?
    }

    let applicable: Bool?
    let show: Bool?
    let status: String?
    let joinedBefore: Bool?
    let steps: [Step]?
    let currentStep: String?
    let welcome: Welcome?
    let profile: Profile?
    let preferences: Preferences?
    let work: Work?
    let signature: Signature?
    let credentials: Credentials?
    let reminders: [HomeMemberReminder]?

    var stepIds: [String] { (steps ?? []).map(\.id) }
    var businessName: String { welcome?.businessName ?? Workspace.shared.current?.name ?? "PawMiaw" }

    /// Hi to the person, not to their title: the account's first name.
    var firstName: String {
        let name = profile?.accountName?.nonEmpty ?? profile?.displayName ?? ""
        return name.split(separator: " ").first.map(String.init) ?? ""
    }

    /// The name a document prints: what they typed, else the account's.
    static func printedName(_ typed: String, _ account: String?) -> String {
        let clean = typed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return clean.isEmpty ? (account ?? "").trimmingCharacters(in: .whitespaces) : clean
    }
}

/// The welcome's words and rules (web lib/member-onboarding.ts).
enum HomeWelcomeText {
    static func stepLabel(_ step: String) -> String {
        switch step {
        case "profile": L("You")
        case "preferences": L("Alerts")
        case "work": L("Your role")
        case "signature": L("Signature")
        default: L("Credentials")
        }
    }

    static func stepPromise(_ step: String) -> String {
        switch step {
        case "profile": L("Your name as it prints, a photo and your phone")
        case "preferences": L("Your language and which alerts reach you")
        case "work": L("Your role, what it lets you do and where")
        case "signature": L("Your signature, adopted once: then signing is one tap")
        default: L("Your license and certifications")
        }
    }

    /// The web's `STEP_ICON` (Lucide).
    static func stepIcon(_ step: String) -> String {
        switch step {
        case "profile": "user-round"
        case "preferences": "bell-ring"
        case "work": "map-pin"
        case "signature": "file-pen-line"
        default: "id-card"
        }
    }

    /// The role said for the business: a groomer business's support staff are its groomers.
    static func roleLabel(_ role: String?, _ categories: [String]) -> String {
        switch role {
        case "owner": return L("Owner")
        case "admin": return L("Admin")
        case "receptionist": return L("Receptionist")
        default: break
        }
        let clinic = categories.contains("vet") || categories.contains("emergency")
        // At a clinic the care role is its groomers, walkers and sitters, never a technician.
        if clinic && role == "care_staff" { return TeamRole.label(role) }
        if clinic { return role == "vet" ? L("Vet") : L("Vet tech / assistant") }
        if categories.contains("groomer") { return L("Groomer") }
        if categories.contains("walker") { return L("Walker") }
        if categories.contains("trainer") { return L("Trainer") }
        if categories.contains("sitter") { return L("Sitter") }
        if categories.contains("boarding") || categories.contains("daycare") { return L("Caregiver") }
        return role == "vet" ? L("Vet") : role == "care_staff" ? TeamRole.label(role) : L("Support staff")
    }

    static func titlePrompt(_ role: String?, _ categories: [String], _ country: String?) -> String {
        let clinic = categories.contains("vet") || categories.contains("emergency")
        if clinic && role == "vet" { return country == "MX" ? L("e.g. Médico Veterinario Zootecnista") : L("e.g. DVM") }
        if clinic && role == "support_staff" { return country == "US" ? L("e.g. Registered Veterinary Technician") : L("e.g. Vet assistant") }
        if categories.contains("groomer") { return L("e.g. Certified groomer") }
        if role == "care_staff" { return L("e.g. Groomer or walker") }
        return L("e.g. Front desk")
    }

    /// What someone with these permissions can do, one plain line each.
    static func abilities(_ permissions: [String]) -> [(icon: String, text: String)] {
        func has(_ p: String) -> Bool { permissions.contains(p) }
        var lines: [(String, String)] = []
        if has("appointments.create") || has("appointments.view") {
            lines.append(("calendar", has("appointments.assign_anyone") ? L("See and book visits for the whole team") : has("appointments.create") ? L("See and book your visits") : L("See the day’s visits")))
        }
        if has("appointments.check_in") || has("appointments.complete") {
            lines.append(("stethoscope", has("appointments.complete") ? L("Check pets in, start and finish visits") : L("Check pets in when they arrive")))
        }
        if has("records.create") { lines.append(("note.text", has("records.approve") ? L("Write clinical notes and records") : L("Write notes for the vet to sign"))) }
        if has("records.approve") { lines.append(("signature", L("Sign records, prescriptions and discharges"))) }
        if has("clients.view") { lines.append(("pawprint.fill", has("clients.assign_anyone") ? L("See every client and their pets") : L("See your clients and their pets"))) }
        if has("billing.record_payment") { lines.append(("creditcard.fill", has("billing.apply_discount") ? L("Charge visits, take payments and give discounts") : L("Charge visits and take payments"))) }
        if has("sales.sell") { lines.append(("bag.fill", has("sales.refund") ? L("Sell at the counter and take returns") : L("Sell at the counter"))) }
        if has("stays.care") || has("stays.manage") { lines.append(("bed.double.fill", has("stays.manage") ? L("Book stays and care for the pets staying in") : L("Care for the pets staying in"))) }
        if has("hospital.care") || has("hospital.manage") { lines.append(("cross.case.fill", has("hospital.manage") ? L("Admit, treat and discharge hospital patients") : L("Give treatments and record vitals in the hospital"))) }
        if has("inventory.adjust") || has("inventory.receive") { lines.append(("shippingbox.fill", L("Receive and count stock"))) }
        if has("staff.invite") || has("staff.edit_roles") { lines.append(("person.3.fill", L("Invite people and set what they can do"))) }
        if has("workspace.edit") { lines.append(("gearshape.fill", L("Change the workspace settings"))) }
        return lines.map { (icon: $0.0, text: $0.1) }
    }

    /// What stays with someone else — so nobody looks for a button that isn't theirs.
    static func handledByOthers(_ permissions: [String]) -> [String] {
        func has(_ p: String) -> Bool { permissions.contains(p) }
        var lines: [String] = []
        if !has("records.approve") && has("records.create") { lines.append(L("Signing records and prescriptions (a vet does)")) }
        if !has("billing.record_payment") && !has("sales.sell") { lines.append(L("Taking payments")) }
        if !has("sales.refund") && has("sales.sell") { lines.append(L("Refunds")) }
        if !has("staff.invite") { lines.append(L("Inviting people")) }
        if !has("billing.manage") { lines.append(L("The plan and billing")) }
        return lines
    }

    static func credentialNoun(_ type: String?) -> String {
        switch type {
        case "cedula_profesional": L("your cédula profesional")
        case "state_license": L("your state license")
        default: L("your professional license")
        }
    }

    static func optionalWhy(_ type: String) -> String? {
        switch type {
        case "dea": L("Only to prescribe controlled substances.")
        case "state_controlled": L("Some states ask for it, besides the DEA, for controlled substances.")
        case "usda_accreditation": L("For official health certificates.")
        case "vet_tech_license": L("Your RVT, LVT or CVT and the state.")
        case "certification": L("Courses and certifications families trust. Shown on your profile.")
        case "other_license": L("The license your country issues to practise.")
        default: nil
        }
    }

    /// The categories of alerts this person's role can see (security alerts always reach them).
    static func alertCategories(_ permissions: [String]) -> [String] {
        let needs: [(String, String)] = [
            ("appointments", "notifications.appointments"),
            ("provider_follow_ups", "notifications.provider_followups"),
            ("records_documentation", "notifications.records_documentation"),
            ("billing", "notifications.billing"),
            ("client_messages", "notifications.client_messages"),
        ]
        return needs.filter { permissions.contains($0.1) }.map(\.0)
    }

    static func alertCopy(_ category: String) -> (title: String, body: String) {
        switch category {
        case "appointments": (L("Visits@alerts"), L("New bookings, arrivals, changes and no-shows."))
        case "provider_follow_ups": (L("Follow-ups"), L("Callbacks, rechecks and lab results to review."))
        case "records_documentation": (L("Records@alerts"), L("Notes waiting for a signature and missing paperwork."))
        case "billing": (L("Money@alerts"), L("Bills to send and payments due."))
        default: (L("Messages@alerts"), L("Families writing to the business."))
        }
    }
}

// MARK: - The welcome

struct HomeWelcomeScreen: View {
    let onClose: () -> Void

    @State private var state: HomeWelcomeState
    @State private var stage: Stage
    @State private var step: String
    @State private var leaving = false

    private enum Stage { case hello, steps, done }

    init(state: HomeWelcomeState, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _state = State(initialValue: state)
        _stage = State(initialValue: state.status == "new" ? .hello : (state.status == "completed" ? .done : .steps))
        _step = State(initialValue: state.currentStep ?? state.stepIds.first ?? "profile")
    }

    var body: some View {
        Group {
            switch stage {
            case .hello: hello
            case .steps: stepView
            case .done: done
            }
        }
        .environment(\.modalAsPage, true)
        .environment(\.welcomeLater, WelcomeLater(leaving: leaving) { later() })
    }

    // MARK: Hello

    private var hello: some View {
        let categories = state.welcome?.categories ?? []
        let label = HomeWelcomeText.roleLabel(state.welcome?.role, categories)
        // Mid-sentence in Spanish the role reads in lower case ("como veterinario").
        let role = LocalizationManager.shared.currentLanguage == .spanish ? label.prefix(1).lowercased() + label.dropFirst() : label
        let minutes = state.stepIds.contains("signature") || state.stepIds.contains("credentials") ? 3 : 2
        return ProviderModal(title: state.businessName, primaryTitle: state.status == "new" ? L("Let’s start") : L("Pick up where I left off"), isWorking: leaving,
                             cancelTitle: L("Later"), onCancel: later, onPrimary: {
                                 step = state.currentStep ?? state.stepIds.first ?? "profile"
                                 stage = .steps
                             }) {
            VStack(alignment: .leading, spacing: 20) {
                HomeBusinessMark(name: state.businessName, logoURL: state.welcome?.logoUrl, size: 96)
                VStack(alignment: .leading, spacing: 6) {
                    Text(state.firstName.isEmpty ? L("Hi!") : LF("Hi, %@!", state.firstName))
                        .font(.brandHeading(32, relativeTo: .largeTitle)).foregroundStyle(Theme.inkStrong)
                    Group {
                        if state.joinedBefore != true, let inviter = state.welcome?.invitedByName {
                            Text(minutes == 1 ? LF("%1$@ invited you as %2$@. It takes about a minute.", inviter, String(role)) : LF("%1$@ invited you as %2$@. It takes about %3$d minutes.", inviter, String(role), minutes))
                        } else {
                            Text(minutes == 1 ? LF("You work here as %@. It takes about a minute.", String(role)) : LF("You work here as %1$@. It takes about %2$d minutes.", String(role), minutes))
                        }
                    }
                    .font(Theme.text(17)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                }
                FilledGrid(minimum: 320, fills: true) {
                    ForEach(state.steps ?? [], id: \.id) { entry in
                        HomeWelcomeLine(icon: HomeWelcomeText.stepIcon(entry.id), text: HomeWelcomeText.stepPromise(entry.id), done: entry.done == true)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: Done

    /// Only what they really added: the photo and the phone are optional.
    private var savedProfile: String {
        switch (state.profile?.photoUrl?.nonEmpty != nil, state.profile?.phone?.nonEmpty != nil) {
        case (true, true): HomeWelcomeText.stepPromise("profile")
        case (true, false): L("Your name and photo")
        case (false, true): L("Your name and phone")
        case (false, false): L("Your name@welcome")
        }
    }

    private var done: some View {
        let waiting = (state.reminders ?? []).contains { $0.id != "finish" }
        return ProviderModal(title: state.firstName.isEmpty ? L("All set!") : LF("All set, %@!", state.firstName), primaryTitle: L("Go to Home"),
                             showsCancel: false, onPrimary: onClose) {
            VStack(alignment: .leading, spacing: 16) {
                IconBadge(icon: "party-popper", accent: Theme.lime, size: 72, iconSize: 32, ink: .strong, washPercent: 45)
                Text(waiting ? L("The rest waits on your Home.") : LF("Your profile at %@ is ready.", state.businessName))
                    .font(Theme.text(17)).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                FilledGrid(minimum: 320, fills: true) {
                    ForEach(state.steps ?? [], id: \.id) { entry in
                        HomeWelcomeLine(icon: HomeWelcomeText.stepIcon(entry.id), text: entry.id == "profile" && entry.done == true ? savedProfile : HomeWelcomeText.stepPromise(entry.id),
                                        done: entry.done == true, later: entry.done != true)
                    }
                }
            }
            .padding(.top, 8)
        }
    }

    // MARK: The steps

    @ViewBuilder
    private var stepView: some View {
        switch step {
        case "profile":
            HomeWelcomeProfileStep(state: state, onSaved: { state = $0 }, onDone: { advance("profile", "done") }, onSkip: { advance("profile", "skip") })
        case "preferences":
            HomeWelcomePreferencesStep(state: state, onDone: { await advanceAsync("preferences", "done") }, onBack: { back("preferences") }, onSkip: { advance("preferences", "skip") })
        case "work":
            HomeWelcomeWorkStep(state: state, onDone: { await advanceAsync("work", "done") }, onBack: { back("work") })
        case "signature":
            HomeWelcomeSignatureStep(state: state, onDone: { await advanceAsync("signature", "done") }, onBack: { back("signature") }, onSkip: { advance("signature", "skip") })
        default:
            HomeWelcomeCredentialsStep(state: state, last: nextStep(after: "credentials") == nil, onReload: { await reload() }, onDone: { await advanceAsync("credentials", "done") }, onBack: { back("credentials") }, onSkip: { advance("credentials", "skip") })
        }
    }

    private func nextStep(after current: String) -> String? {
        let ids = state.stepIds
        guard let index = ids.firstIndex(of: current), index + 1 < ids.count else { return nil }
        return ids[index + 1]
    }

    private func back(_ current: String) {
        let ids = state.stepIds
        if let index = ids.firstIndex(of: current), index > 0 { step = ids[index - 1] } else { stage = .hello }
    }

    private func advance(_ from: String, _ action: String) {
        Task { await advanceAsync(from, action) }
    }

    /// Marks the step (the profile's save marks it itself), then the next one, or the done page.
    private func advanceAsync(_ from: String, _ action: String) async {
        do {
            if action == "skip" || from != "profile" {
                state = try await API.post("/provider-member-onboarding/steps/\(from)", body: ["action": action])
            }
            if let next = nextStep(after: from) {
                step = next
                return
            }
            state = try await API.post("/provider-member-onboarding/finish", body: [:])
            stage = .done
            announceDataChanged()
        } catch {
            Toast.error(errorText(error, fallback: L("Could not save this step.")))
        }
    }

    private func reload() async {
        if let fresh: HomeWelcomeState = try? await API.get("/provider-member-onboarding"), fresh.applicable == true { state = fresh }
    }

    private func later() {
        leaving = true
        Task {
            defer { leaving = false }
            do {
                let _: EmptyResponse = try await API.post("/provider-member-onboarding/dismiss", body: [:])
                announceDataChanged()
                onClose()
            } catch {
                Toast.error(errorText(error, fallback: L("Could not save. Try again.")))
            }
        }
    }
}

/// The business the person joined: its logo, or its initials (web `BusinessMark`: a tile, 32 / 48 / 96, chip / box / card corners).
struct HomeBusinessMark: View {
    let name: String
    let logoURL: String?
    var size: CGFloat = 48

    private var radius: CGFloat { size >= 96 ? Theme.cardRadius : (size >= 48 ? Theme.boxRadius : Theme.chipRadius) }

    var body: some View {
        let initials = name.split(separator: " ").prefix(2).compactMap { $0.first.map { String($0).uppercased() } }.joined()
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(Theme.surface)
            if let url = APIConfig.assetURL(logoURL) {
                AsyncImage(url: url) { image in image.resizable().scaledToFit().padding(4) } placeholder: { Color.clear }
            } else {
                Text(initials.isEmpty ? "P" : initials).font(.brandHeading(size >= 96 ? 30 : (size >= 48 ? 16 : 12), relativeTo: .headline)).foregroundStyle(Theme.blue)
            }
        }
        .frame(width: size, height: size)
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
        .cardShadow()
    }
}

/// One step in a list: its icon (a check once done), what it is, and "Later" when it waits.
private struct HomeWelcomeLine: View {
    let icon: String
    let text: String
    let done: Bool
    var later = false

    var body: some View {
        HStack(spacing: 12) {
            if done { HomeDisc(icon: "check", size: 36, iconSize: 18, fill: Theme.blueFixed, ink: .white) } else { FormMark(icon, hue: later ? .butter : .sky, size: 36) }
            Text(text).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if later { Text(L("Later")).font(Theme.text(13, weight: .bold)).foregroundStyle(Theme.inkSoft) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, minHeight: 60, maxHeight: .infinity, alignment: .leading)
        .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// "Later", in every step's header: closes the welcome and Home keeps the reminders.
struct WelcomeLater {
    var leaving = false
    var action: () -> Void = {}
}

extension EnvironmentValues {
    @Entry var welcomeLater = WelcomeLater()
}

/// A step's page: the drawers' header with the steps as bars, its questions, and one button.
/// "Skip this step" sits quiet under it where the step can wait.
struct HomeWelcomeStepFrame<Content: View>: View {
    let state: HomeWelcomeState
    let step: String
    let title: String
    /// One short line, when the title doesn't say it all.
    var line: String? = nil
    let nextLabel: String
    var form: FormState? = nil
    var busy: Bool = false
    var nextDisabled: Bool = false
    /// Said instead of the button while something is missing.
    var hint: String? = nil
    var onHint: (() -> Void)? = nil
    var note: String? = nil
    let onNext: () -> Void
    var onBack: (() -> Void)? = nil
    var onSkip: (() -> Void)? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.welcomeLater) private var later

    var body: some View {
        let ids = state.stepIds
        ProviderModal(title: title, form: form, primaryTitle: nextLabel, isWorking: busy || later.leaving, cancelTitle: L("Later"),
                      steps: ModalSteps(ids.map { HomeWelcomeText.stepLabel($0) }, current: ids.firstIndex(of: step) ?? 0), onBack: onBack,
                      secondaryActions: onSkip.map { [ModalAction(L("Skip this step"), variant: .ghost, tint: Theme.blue, action: $0)] } ?? [],
                      primaryDisabled: nextDisabled, primaryHint: hint, onHint: onHint, primaryNote: note, onCancel: later.action, onPrimary: onNext) {
            VStack(alignment: .leading, spacing: 20) {
                if let line { OnboardLine(line) }
                content()
            }
        }
    }
}

/// A titled part of a step.
struct HomeWelcomeBlock<Content: View>: View {
    let systemImage: String
    var hue: Hue = .sky
    let title: String
    var hint: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        FormBlock(hue: hue, title: title, hint: hint, systemImage: systemImage) { content() }
    }
}

// MARK: - 1. You

private struct HomeWelcomeProfileStep: View {
    let state: HomeWelcomeState
    let onSaved: (HomeWelcomeState) -> Void
    let onDone: () -> Void
    let onSkip: () -> Void

    @StateObject private var form = FormState()
    @State private var name = ""
    @State private var title = ""
    @State private var phone = ""
    @State private var photo = PhotoDraft()
    @State private var uploading = false
    @State private var saving = false
    @State private var started = false

    private struct Uploaded: Decodable { let photoUrl: String? }
    @State private var photoURL: String?

    var body: some View {
        let categories = state.welcome?.categories ?? []
        let role = HomeWelcomeText.roleLabel(state.welcome?.role, categories)
        let shown = HomeWelcomeState.printedName(name, state.profile?.accountName)
        HomeWelcomeStepFrame(state: state, step: "profile", title: L("You, on the team"), line: L("This name is on what you sign."),
                             nextLabel: L("Save and continue"), form: form, busy: saving, onNext: save, onSkip: onSkip) {
            OnboardColumns {
                FormBlock(question: .who, title: L("Photo and name")) {
                    // The photo goes up as soon as it is chosen (the welcome saves it on its own).
                    PhotoField(label: L("Photo"), currentURL: photoURL ?? state.profile?.photoUrl, draft: $photo, shape: .circle, allowsRemove: false)
                        .disabled(uploading)
                    PMTextField(L("Name as it prints on documents"), text: $name, key: "name", form: form, capitalization: .words)
                    PMTextField(L("Title"), text: $title, prompt: HomeWelcomeText.titlePrompt(state.welcome?.role, categories, state.welcome?.country), optional: true)
                    // How it prints: the line under a signature.
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L("How it prints")).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                        Rectangle().fill(Theme.borderStrong).frame(height: 1).padding(.top, 18)
                        Text(shown.isEmpty ? "—" : shown).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                        Text(title.nonEmpty ?? role).font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
                        Text(state.businessName).font(Theme.captionFont).foregroundStyle(Theme.inkSoft)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                    .accessibilityElement(children: .combine)
                }
            } trailing: {
                FormBlock(question: .contact, title: L("Phone"), hint: L("So the team can reach you.")) {
                    PhoneField(L("Mobile phone"), phone: $phone, key: "phone", form: form, optional: true)
                }
            }
        }
        .onAppear {
            guard !started else { return }
            started = true
            name = state.profile?.displayName ?? state.profile?.accountName ?? ""
            title = state.profile?.professionalTitle ?? ""
            phone = state.profile?.phone ?? ""
        }
        .onChange(of: photo.data) { _, data in
            guard let data else { return }
            Task { await upload(data) }
        }
    }

    private func upload(_ data: Data) async {
        uploading = true
        defer { uploading = false; photo = PhotoDraft() }
        do {
            let result: Uploaded = try await ImageUpload.upload(data, to: "/provider-member-onboarding/photo")
            photoURL = result.photoUrl
            announceDataChanged()
        } catch {
            Toast.error(errorText(error, fallback: L("Could not upload the photo.")))
        }
    }

    private func save() {
        let clean = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let digits = phone.filter(\.isNumber)
        guard form.check([
            ("name", clean.count < 2 ? L("Type your name as it should print.") : nil),
            ("phone", !phone.trimmingCharacters(in: .whitespaces).isEmpty && digits.count < 10 ? L("Finish the phone number, or leave it empty.") : nil),
        ]) else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let next: HomeWelcomeState = try await API.put("/provider-member-onboarding/profile", body: ["displayName": clean, "professionalTitle": title.nonEmpty, "phone": phone.nonEmpty])
                onSaved(next)
                announceDataChanged()
                onDone()
            } catch {
                form.apply(error, known: ["displayName": "name", "phone": "phone"])
            }
        }
    }
}

// MARK: - 2. Language and alerts

private struct HomeWelcomePreferencesStep: View {
    let state: HomeWelcomeState
    let onDone: () async -> Void
    let onBack: () -> Void
    let onSkip: () -> Void

    @EnvironmentObject private var workspace: Workspace
    @State private var language = "es"
    @State private var channels: [String: (inApp: Bool, email: Bool)] = [:]
    @State private var saved: [String: TeamNotificationPreference] = [:]
    @State private var timezone: String?
    @State private var loaded = false
    @State private var busy = false
    @State private var started = false

    private var categories: [String] { HomeWelcomeText.alertCategories(state.work?.permissions ?? []) }

    var body: some View {
        HomeWelcomeStepFrame(state: state, step: "preferences", title: L("Language and alerts"), line: L("You can change both any time in Settings."),
                             nextLabel: L("Save and continue"), busy: busy, onNext: save, onBack: onBack, onSkip: onSkip) {
            OnboardColumns {
                HomeWelcomeBlock(systemImage: "languages", hue: .lavender, title: L("Your language")) {
                    ChoiceCards(options: [("es", "Español", nil), ("en", "English", nil)], selection: $language)
                }
            } trailing: {
                HomeWelcomeBlock(systemImage: "bell-ring", hue: .butter, title: L("Alerts from this workspace"), hint: L("Security alerts always reach you.")) {
                    if !loaded {
                        ProgressView().frame(maxWidth: .infinity)
                    } else if categories.isEmpty {
                        Text(L("Your role gets no workspace alerts yet. Security alerts always reach you.")).font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
                    } else {
                        alerts
                    }
                }
            }
        }
        .task {
            guard !started else { return }
            started = true
            language = state.preferences?.language ?? LocalizationManager.shared.currentLanguage.rawValue
            await load()
        }
    }

    /// One row a kind of alert, with its two switches at the end: "App" and "Email".
    private var alerts: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Spacer()
                Text(L("In app")).frame(width: 64)
                Text(L("Email")).frame(width: 64)
            }
            .font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkSoft)
            .accessibilityHidden(true)
            ForEach(categories, id: \.self) { category in
                let copy = HomeWelcomeText.alertCopy(category)
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(copy.title).font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.inkStrong)
                        Text(copy.body).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    channelSwitch(category, email: false, label: "\(copy.title), \(L("In app"))")
                    channelSwitch(category, email: true, label: "\(copy.title), \(L("Email"))")
                }
                .padding(.vertical, 10)
                .overlay(alignment: .bottom) { if category != categories.last { Rectangle().fill(Theme.borderSoft).frame(height: 1) } }
            }
        }
    }

    /// Only the switch: a hidden label would still take its height in so narrow a column.
    private func channelSwitch(_ category: String, email: Bool, label: String) -> some View {
        Toggle(isOn: binding(category, email: email)) { EmptyView() }
            .toggleStyle(PMSwitchStyle()).frame(width: 32).frame(width: 64)
            .accessibilityLabel(label)
    }

    private func binding(_ category: String, email: Bool) -> Binding<Bool> {
        Binding(
            get: { email ? (channels[category]?.email ?? false) : (channels[category]?.inApp ?? true) },
            set: { value in
                var current = channels[category] ?? (inApp: true, email: false)
                if email { current.email = value } else { current.inApp = value }
                channels[category] = current
            }
        )
    }

    private func load() async {
        defer { loaded = true }
        guard let clinicId = workspace.current?.clinicId else { return }
        let answer: TeamNotificationPreferences? = try? await API.get("/notification-preferences", query: ["contextType": "provider_workspace", "contextId": clinicId])
        let items = answer?.items ?? []
        saved = Dictionary(items.map { ($0.category, $0) }, uniquingKeysWith: { first, _ in first })
        timezone = items.first?.timezone
        for category in categories {
            let item = saved[category]
            channels[category] = (item?.inAppEnabled ?? true, item?.emailEnabled ?? (category == "appointments" || category == "provider_follow_ups"))
        }
    }

    private func save() {
        guard let clinicId = workspace.current?.clinicId else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                if !categories.isEmpty {
                    let rows: [[String: Any]] = categories.map { category in
                        let item = saved[category]
                        let chosen = channels[category] ?? (inApp: true, email: false)
                        let leads = item?.reminderLeadTimes ?? []
                        return ["category": category, "inAppEnabled": chosen.inApp, "emailEnabled": chosen.email, "pushEnabled": item?.pushEnabled ?? true, "smsEnabled": false, "reminderLeadTimes": leads.isEmpty ? [24 * 60, 0] : leads]
                    }
                    let _: EmptyResponse = try await API.put("/notification-preferences", body: [
                        "contextType": "provider_workspace", "contextId": clinicId,
                        "timezone": timezone ?? TimeZone.current.identifier, "categories": rows,
                    ])
                }
                if state.preferences?.languageChosen != true || state.preferences?.language != language {
                    let _: EmptyResponse = try await API.patch("/users/me/preferences", body: ["preferredLanguage": language])
                }
                // Saved before the language changes: the welcome picks up at the next step.
                await onDone()
                if let chosen = AppLanguage(rawValue: language), chosen != LocalizationManager.shared.currentLanguage {
                    LocalizationManager.shared.setLanguage(chosen)
                }
            } catch {
                Toast.error(errorText(error, fallback: L("Could not save this step.")))
            }
        }
    }
}

// MARK: - 3. Where and how you work

private struct HomeWelcomeWorkStep: View {
    let state: HomeWelcomeState
    let onDone: () async -> Void
    let onBack: () -> Void
    @State private var busy = false

    var body: some View {
        let permissions = state.work?.permissions ?? []
        let can = HomeWelcomeText.abilities(permissions)
        let others = HomeWelcomeText.handledByOthers(permissions)
        let role = HomeWelcomeText.roleLabel(state.work?.role ?? state.welcome?.role, state.welcome?.categories ?? [])
        let places = state.work?.locations ?? []
        let count = state.work?.locationCount ?? places.count
        HomeWelcomeStepFrame(state: state, step: "work", title: L("Where and how you work"), line: L("Nothing to fill in: just check it looks right."),
                             nextLabel: L("Looks right"), busy: busy,
                             note: state.welcome?.invitedByName.map { LF("Something off? Ask %@ to change it.", $0) } ?? L("Something off? Ask the owner to change it."),
                             onNext: { busy = true; Task { await onDone(); busy = false } }, onBack: onBack) {
            OnboardColumns {
                HomeWelcomeBlock(systemImage: "user-cog", title: role) {
                    if can.isEmpty {
                        Text(L("Your role can’t do anything yet. Ask the owner to give it permissions.")).font(Theme.smallFont).foregroundStyle(Theme.inkSoft)
                    } else {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(can, id: \.text) { line in
                                HStack(alignment: .center, spacing: 12) {
                                    FormMark(line.icon, hue: .sky, size: 32)
                                    Text(line.text).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong).fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                    }
                    if !others.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(L("Someone else handles")).font(Theme.text(13, weight: .bold)).foregroundStyle(Theme.inkSoft)
                            Text(others.joined(separator: " · ")).font(Theme.smallFont).foregroundStyle(Theme.inkSoft).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 6)
                    }
                }
            } trailing: {
                HomeWelcomeBlock(systemImage: "map-pin", hue: .mint, title: L("Where you work"), hint: state.work?.everyLocation == true ? nil : L("You see the visits, bills and stays of these locations.")) {
                    if state.work?.everyLocation == true {
                        GlyphLabel(count > 1 ? LF("Every location (%d)", count) : LF("At %@", places.first?.name ?? state.businessName), icon: "check")
                            .font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                    }
                    if state.work?.everyLocation != true || count > 1 {
                        FlowLayout(spacing: 8) {
                            ForEach(places) { place in
                                HueChip(text: (place.name ?? "—") + (place.isPrimary == true ? " · " + L("main") : ""), hue: .grey, systemImage: "mappin")
                            }
                        }
                    }
                }
            }
        }
    }
}
