//
//  TeamPatientAccess.swift
//  PawMiawNegocios
//
//  Settings › Patient history (docs/patient-access.md in PawMiawIos): whether
//  vets and support staff read every patient's history or only the ones in
//  their care, and how long care keeps one open. Owners and admins only. A
//  business from before the choice has nothing chosen: everyone keeps what
//  they had, and Home asks. Each person's own setting is in their access.
//

import SwiftUI

/// `GET/PUT /provider-patients/access-settings`.
struct TeamPatientAccess: Decodable, Equatable {
    /// "all", "assigned", or nil while nobody has chosen.
    let patientAccess: String?
    let careDays: Int?
    let careDaysChoices: [Int]?
    /// Not chosen yet, and there is someone on the team it is about.
    let needsChoice: Bool?
    /// After saving: people limited by hand who stay with only their patients.
    let keptLimited: Int?

    static let path = "/provider-patients/access-settings"

    static func daysLabel(_ days: Int) -> String {
        days == 0 ? L("Until it ends") : LP(days, "1 day", "%d days")
    }
}

/// One person's own setting, as the access sheet chooses it.
enum TeamPatientChoice: String, CaseIterable {
    case same, all, assigned

    init(_ saved: String?) { self = saved.flatMap(TeamPatientChoice.init(rawValue:)) ?? .same }

    /// What the server keeps: nil = what the business chose.
    var value: String? { self == .same ? nil : rawValue }

    /// The care role's own rule is its pets, whatever the business chose.
    func label(role: String) -> String {
        switch self {
        case .same: role == "care_staff" ? L("As the role says: only the pets in their care") : L("Same as the business")
        case .all: L("All@patients")
        case .assigned: L("Only assigned")
        }
    }
}

struct TeamPatientAccessSection: View {
    @StateObject private var flash = TeamSavedFlash()
    @State private var settings: TeamPatientAccess?
    @State private var failed = false
    /// The server doesn't have it yet.
    @State private var missing = false
    @State private var choice: String?
    @State private var days = 7
    @State private var saving = false
    @State private var kept = 0

    private var dirty: Bool {
        guard let settings else { return false }
        let daysChanged = choice == "assigned" && days != (settings.careDays ?? 7)
        return choice != settings.patientAccess || daysChanged
    }

    var body: some View {
        if let settings {
            card(settings)
        } else if missing {
            EmptyView()
        } else if failed {
            TeamPanel(title: L("Who sees it"), systemImage: "file-heart", tint: Hue.mint.color, look: .settings) {
                VStack(spacing: 12) {
                    Text(L("Could not load this setting.")).font(Theme.text(16, weight: .bold)).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.center)
                    PMButton(L("Try again"), variant: .outline) { Task { await load() } }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
            }
        } else {
            TeamPanel(title: L("Who sees it"), systemImage: "file-heart", tint: Hue.mint.color, look: .settings) {
                ProgressView().frame(maxWidth: .infinity, minHeight: 120)
            }
            .task { await load() }
        }
    }

    private func card(_ settings: TeamPatientAccess) -> some View {
        TeamSaveSection(
            title: L("Who sees it"),
            subtitle: L("Whose history your vets and support staff see."),
            systemImage: "file-heart",
            tint: Hue.mint.color,
            look: .settings,
            state: flash.state(saving: saving, dirty: dirty),
            onSave: { save() },
            onDiscard: { reset(settings) }
        ) {
            OptionCards(options: [
                OptionCard("all", title: L("All patients"), description: L("Vets and support staff see any patient’s history in the business, at every location."), icon: "users-round", accent: Hue.mint.color, badge: L("Recommended")),
                OptionCard("assigned", title: L("Only assigned patients"), description: L("They see their clients’ pets and the ones in their care: visits, stays, hospital, and follow-ups from their visits."), icon: "user-round", accent: Theme.aqua),
            ], selection: Binding(get: { choice }, set: { next in
                withAnimation(.easeOut(duration: 0.18)) {
                    flash.clear()
                    kept = 0
                    choice = next
                }
            }))
            .disabled(saving)
            if choice == "assigned" {
                MenuField(
                    label: L("How long they keep seeing the history after care ends"),
                    options: Array(Set((settings.careDaysChoices ?? [0, 3, 7, 14, 30]) + [days])).sorted().map { ($0, TeamPatientAccess.daysLabel($0)) },
                    selection: Binding(get: { days }, set: { flash.clear(); days = $0 })
                )
                .disabled(saving)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
            if kept > 0 {
                NoticeCard(tone: .warning, message: LP(kept, "1 person you had already limited still sees only their patients. Change it in Team.", "%d people you had already limited still see only their patients. Change it in Team."), icon: "eye-off")
            }
            Text(L("Seeing isn’t changing: editing, signing, prescribing and charging depend on each person’s permissions. Whoever hands over or charges medicines still sees everyone’s prescriptions. Each time someone opens a history, it is recorded."))
                .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func reset(_ settings: TeamPatientAccess) {
        choice = settings.patientAccess
        days = settings.careDays ?? 7
    }

    private func load() async {
        do {
            let loaded: TeamPatientAccess = try await API.get(TeamPatientAccess.path)
            settings = loaded
            reset(loaded)
            failed = false
        } catch is CancellationError {
        } catch {
            if (error as? APIError)?.status == 404 { missing = true }
            failed = settings == nil
        }
    }

    private func save() {
        guard let settings, !saving else { return }
        var body: [String: Any?] = [:]
        if let choice, choice != settings.patientAccess { body["patientAccess"] = choice }
        if choice == "assigned", days != (settings.careDays ?? 7) { body["careDays"] = days }
        guard !body.isEmpty else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                let saved: TeamPatientAccess = try await API.put(TeamPatientAccess.path, body: body)
                self.settings = saved
                reset(saved)
                kept = saved.keptLimited ?? 0
                flash.mark()
                announceDataChanged()
            } catch {
                Toast.error(errorText(error, fallback: L("Could not save. Try again.")))
            }
        }
    }
}
