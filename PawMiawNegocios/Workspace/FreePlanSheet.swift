//
//  FreePlanSheet.swift
//  PawMiawNegocios
//
//  "Continue on Free": the owner of a business in its free days, or whose plan or free
//  days ended, moves it to the Free plan (the Subscription page, the plans, the paused
//  screen). It reads what would
//  change (`GET /provider-subscriptions/free/preview`: the people who pause, the
//  invitations withdrawn, the locations), lets the owner choose the location that stays
//  open (the main one unless they pick another), and moves it
//  (`POST /provider-subscriptions/free { keepLocationId }`). Nothing is deleted: people
//  and locations come back when the business upgrades; "You are on Free now" says who waits.
//  (paw-miaw-backend src/routes/provider-billing.ts, src/lib/provider-free-plan.ts.)
//

import SwiftUI

/// What moving to Free would change (`GET /provider-subscriptions/free/preview`).
struct FreePlanPreview: Decodable {
    struct Member: Decodable, Identifiable {
        let memberId: String
        let userId: String?
        let name: String
        let role: String?
        var id: String { memberId }
    }

    struct Location: Decodable, Identifiable {
        let id: String
        let name: String
        let isPrimary: Bool?
    }

    struct Storage: Decodable {
        let usedBytes: Double?
        let limitBytes: Double?
    }

    struct Limits: Decodable {
        let users: Int?
        let locations: Int?
        let storageBytes: Double?
        let olfatoMonthlyQuestions: Int?
    }

    let fits: Bool?
    let members: [Member]
    let pendingInvitations: Int?
    let locations: [Location]
    let storage: Storage?
    let limits: Limits?
}

private struct FreePlanAnswer: Decodable {
    let pausedMembers: Int?
    let withdrawnInvitations: Int?
    let pausedLocations: Int?
}

struct WorkspaceFreePlanSheet: View {
    let workspace: ProviderWorkspace
    var doneTitle: String = L("Done")
    /// After the move, once "You are on Free now" is read: the workspace is read again.
    let onMoved: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var preview: FreePlanPreview?
    @State private var loadError: String?
    @State private var keep = ""
    @State private var working = false
    @State private var done: PlanDonePage.Kind?
    @State private var leaving = false

    var body: some View {
        Group {
            if let done {
                PlanDonePage(kind: done, doneTitle: doneTitle, isWorking: leaving) { finish() }
            } else {
                question
            }
        }
        .presentationDetents([.large])
        .task { await load() }
        // Swiped away on the last page: the plan already changed.
        .onDisappear { if done != nil, !leaving { Task { await onMoved() } } }
    }

    private func finish() {
        leaving = true
        Task { await onMoved(); announceDataChanged(); dismiss() }
    }

    private var question: some View {
        ProviderModal(title: L("Continue on the Free plan"), systemImage: "leaf", accent: .mint,
                      primaryTitle: L("Continue on Free"), isWorking: working, primaryIcon: "check",
                      primaryDisabled: preview == nil, onPrimary: { choose() }) {
            if let preview {
                content(preview)
            } else if let loadError {
                ErrorState(message: loadError) { await load() }
            } else {
                LoadingState()
            }
        }
    }

    @ViewBuilder private func content(_ preview: FreePlanPreview) -> some View {
        let storage = PlanLimitRefusal.bytes(preview.limits?.storageBytes ?? preview.storage?.limitBytes ?? 1_073_741_824)
        Text(LF("On Free you work on your own at one location, with %@ for files. Nothing is deleted.", storage))
            .font(Theme.text(15)).foregroundStyle(Theme.inkStrong)
            .fixedSize(horizontal: false, vertical: true)
        if !preview.members.isEmpty {
            ModalSection(title: L("These people pause"), subtitle: L("They keep their history and come back when you upgrade."), systemImage: "user-round-x") {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(preview.members) { member in
                        HStack(spacing: 10) {
                            Avatar(name: member.name, size: 32)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(member.name).font(Theme.text(15, weight: .semibold)).foregroundStyle(Theme.inkStrong)
                                if let role = member.role {
                                    Text(WorkspaceRole.label(role)).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                                }
                            }
                        }
                    }
                }
            }
        }
        if preview.locations.count > 1 {
            ModalSection(title: L("Location that stays open"), subtitle: L("The others pause, with their visits waiting to be moved."), systemImage: "map-pin") {
                ChoiceCards(options: preview.locations.map { (value: $0.id, title: $0.name, subtitle: $0.isPrimary == true ? L("Main") : nil) }, selection: $keep)
            }
        }
        if let invitations = preview.pendingInvitations, invitations > 0 {
            HStack(alignment: .top, spacing: 8) {
                Glyph("mail-x", size: 16).foregroundStyle(Theme.inkSoft).padding(.top, 2)
                Text(invitations == 1 ? L("1 pending invitation is withdrawn.") : LF("%d pending invitations are withdrawn.", invitations))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
            }
        }
    }

    private func load() async {
        do {
            let answer: FreePlanPreview = try await API.get("/provider-subscriptions/free/preview")
            preview = answer
            loadError = nil
            // The main location stays unless the owner picks another.
            if keep.isEmpty || !answer.locations.contains(where: { $0.id == keep }) {
                keep = answer.locations.first(where: { $0.isPrimary == true })?.id ?? answer.locations.first?.id ?? ""
            }
        } catch is CancellationError {
        } catch {
            loadError = errorText(error)
        }
    }

    private func choose() {
        working = true
        Task {
            defer { working = false }
            do {
                var body: [String: Any?] = [:]
                if !keep.isEmpty { body["keepLocationId"] = keep }
                let moved: FreePlanAnswer = try await API.post("/provider-subscriptions/free", body: body)
                withAnimation { done = .free(pausedPeople: moved.pausedMembers ?? 0, pausedLocations: moved.pausedLocations ?? 0) }
            } catch {
                // plan_running, free_plan_used, billing_review, owner_only, invalid_location: the server's sentence.
                Toast.error(error)
                if (error as? APIError)?.code == "invalid_location" { await load() }
            }
        }
    }
}
