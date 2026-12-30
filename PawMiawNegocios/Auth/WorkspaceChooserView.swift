//
//  WorkspaceChooserView.swift
//  PawMiawNegocios
//
//  Choose a business; or, with none yet, join a team or open one.
//

import SwiftUI

struct WorkspaceChooserView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var session: SessionStore

    var body: some View {
        NavigationStack {
            PageScroll(refresh: { await workspace.load() }) {
                ModuleHeader(icon: "building-2", title: L("Which business are you working in?"))
                ForEach(workspace.workspaces) { item in
                    Button {
                        Task { await workspace.choose(item) }
                    } label: {
                        Card {
                            ListRow(title: item.name, subtitle: WorkspaceRole.label(item.role), detail: item.address, showsChevron: true, leading: {
                                Avatar(name: item.name, imageURL: item.logoUrl, size: 48)
                            }, trailing: { EmptyView() })
                        }
                    }
                    .buttonStyle(.plain)
                }
                WorkspaceInvitations()
                PMButton(L("Sign out"), variant: .outline, fullWidth: true) { Task { await session.signOut() } }
            }
            .navigationTitle(L("Businesses"))
        }
    }
}

/// No business yet: the invitations waiting first, then the two ways to start.
struct NoWorkspaceView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var session: SessionStore
    /// The plans, for someone whose Free business is already another one.
    @State private var choosingPlan = false
    @State private var opening = false
    @State private var checking = false
    /// Bumped by "Check again": the invitations are read again.
    @State private var checks = 0

    private func checkAgain() async {
        checking = true
        defer { checking = false }
        checks += 1
        if let error = await workspace.load(showLoading: false), !(error is CancellationError) { Toast.error(error) }
    }

    var body: some View {
        PlanHeroPage(art: .crew, hue: .sky, title: L("Let's get you set up"), linkTitle: L("Sign out"), onLink: { Task { await session.signOut() } }) {
            VStack(alignment: .leading, spacing: 16) {
                WorkspaceInvitations(retry: checks)
                FilledGrid(minimum: 320, fills: true) {
                    OnboardTile(title: L("Open my business"), detail: L("Start free. No card."), icon: "store", hue: .sky, isWorking: opening) { openBusiness() }.disabled(opening)
                    join
                }
            }
        }
        .environment(\.modalAsPage, true)
        .sheet(isPresented: $choosingPlan) {
            OnboardPlansScreen(workspace: nil, onClose: { _ in choosingPlan = false }).presentationSizing(.page)
        }
    }

    /// The business opens on Free, and setup starts; what else it may have is asked once it is ready.
    private func openBusiness() {
        opening = true
        Task {
            defer { opening = false }
            do {
                let _: EmptyResponse = try await API.post("/provider-subscriptions/free", body: ["newWorkspace": true])
                await workspace.load(showLoading: false)
            } catch let error as APIError where error.code == "free_plan_used" {
                choosingPlan = true
            } catch is CancellationError {
            } catch { Toast.error(error) }
        }
    }

    private var join: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        return HStack(alignment: .top, spacing: 14) {
            FormMark("users-round", hue: .lavender, size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Join a team")).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                Text(LF("Ask them to invite %@. The invitation shows up here.", session.user?.email ?? "")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
                Button { Task { await checkAgain() } } label: {
                    HStack(spacing: 8) {
                        Text(L("Check again")).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blueText)
                        if checking { ProgressView().controlSize(.small) }
                    }
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(checking)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.surface, in: shape)
        .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
    }
}

private struct WorkspaceInvitation: Decodable, Identifiable {
    let id: String
    let workspaceName: String
    let role: String
    let inviterName: String?
    let expiresAt: String?
    /// Where they would work (empty or missing: every location).
    let locationNames: [String]?
}

struct WorkspaceInvitationsScreen: View {
    var body: some View {
        let section = ProviderSection.workspaceInvitations
        PageScroll {
            ModuleHeader(icon: section.headerIcon, title: section.title, accent: section.headerAccent)
            WorkspaceInvitations(showEmpty: true, showsHeading: false)
        }
        .providerPage(section.title, root: true)
    }
}

private struct WorkspaceInvitations: View {
    @EnvironmentObject private var workspace: Workspace
    @State private var invitations: [WorkspaceInvitation]?
    @State private var error: String?
    @State private var joining: String?
    @State private var declining: WorkspaceInvitation?

    var showEmpty = false
    var showsHeading = true
    /// A new number reads them again.
    var retry = 0

    var body: some View {
        Group {
            if let error {
                ErrorState(message: error, title: L("We couldn’t read your invitations.")) { await load() }
            } else if let invitations, !invitations.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    if showsHeading { SectionHeading(title: L("Business invitations")) }
                    ForEach(invitations) { invitation in
                        Card {
                            ListRow(title: invitation.workspaceName,
                                    subtitle: WorkspaceRole.label(invitation.role),
                                    detail: [
                                        invitation.inviterName.map { LF("Invited by %@", $0) },
                                        (invitation.locationNames ?? []).isEmpty ? nil : LF("At %@", (invitation.locationNames ?? []).joined(separator: ", ")),
                                        invitation.expiresAt.map { LF("Expires %@", DateText.date($0)) },
                                    ].compactMap { $0 }.joined(separator: " · "),
                                    leading: { Avatar(name: invitation.workspaceName, size: 44) },
                                    trailing: { EmptyView() })
                            PMButton(L("Join team"), fullWidth: true, isWorking: joining == invitation.id) {
                                joining = invitation.id
                                Task { await join(invitation) }
                            }
                            .disabled(joining != nil)
                            PMButton(L("Decline"), variant: .ghost, fullWidth: true) { declining = invitation }
                                .disabled(joining != nil)
                        }
                    }
                }
            } else if invitations != nil, showEmpty {
                EmptyState(systemImage: "mail", title: L("No business invitations"),
                           message: L("Invitations sent to your account will appear here."))
            } else if invitations == nil {
                LoadingState()
            }
        }
        .sheet(item: $declining) { invitation in
            ConfirmSheet(title: LF("Decline the invitation from %@?", invitation.workspaceName), message: L("If you change your mind, the team has to invite you again."),
                         confirmTitle: L("Decline"), destructive: true) { _ in
                try await API.send("POST", "/provider-workspace-invitations/\(invitation.id)/decline", body: [:])
                Toast.show(L("Invitation declined."))
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    await load()
                }
            }
        }
        .task(id: retry) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        error = nil
        do {
            invitations = try await API.get("/provider-workspace-invitations/mine")
        } catch is CancellationError {
        } catch let failure as APIError where failure.status == 404 {
            // Older servers still accept the invitation through its email link.
            invitations = []
        } catch {
            self.error = errorText(error)
        }
    }

    private func join(_ invitation: WorkspaceInvitation) async {
        defer { joining = nil }
        do {
            let joined: ProviderWorkspace = try await API.post("/provider-workspace-invitations/\(invitation.id)/accept", body: [:])
            await workspace.openJoinedBusiness(joined)
        } catch {
            // The business has no free seat: the plan sheet, for its owner to resolve (not this person's plan).
            if var full = PlanLimitRefusal(error), full.code == "seat_limit_reached" {
                full.notYours = true
                PlanLimit.show(full)
                return
            }
            Toast.error(errorText(error))
            if let refusal = error as? APIError, refusal.status == 404 { await load() }
        }
    }
}
