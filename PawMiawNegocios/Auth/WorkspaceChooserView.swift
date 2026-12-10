//
//  WorkspaceChooserView.swift
//  PawMiawNegocios
//
//  Choose a business, join a team, or start setting up a new business.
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

struct NoWorkspaceView: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var session: SessionStore
    /// The plans, in the app: the web's checkout makes the business (PlanPurchase).
    @State private var choosingPlan = false
    @State private var checking = false

    private func checkAgain() async {
        checking = true
        defer { checking = false }
        if let error = await workspace.load(showLoading: false) {
            if !(error is CancellationError) { Toast.error(error) }
        } else if workspace.workspaces.isEmpty {
            Toast.error(L("We didn’t find your business yet. If you just paid, wait a minute and check again. Don’t pay again."))
        }
    }

    var body: some View {
        PageScroll(refresh: { await workspace.load() }) {
            VStack(spacing: 16) {
                Image("BusinessMark").resizable().scaledToFit().frame(width: 88, height: 88)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                WorkspaceInvitations(showNewBusiness: true) { choosingPlan = true }
                PMButton(L("I already did: check again"), variant: .outline, fullWidth: true, isWorking: checking) { Task { await checkAgain() } }
                PMButton(L("Sign out"), variant: .outline, fullWidth: true) { Task { await session.signOut() } }
            }
            .padding(.top, 40)
            .frame(maxWidth: .infinity)
        }
        .sheet(isPresented: $choosingPlan) {
            OnboardPlansScreen(workspace: nil) { choosingPlan = false }
        }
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

    var showNewBusiness = false
    var showEmpty = false
    var showsHeading = true
    var create: (() -> Void)?

    var body: some View {
        Group {
            if let error {
                ErrorState(message: error) { await load() }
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
                if showNewBusiness, let create {
                    PMButton(L("Create my business"), variant: .outline, fullWidth: true, action: create)
                }
            } else if invitations != nil, showNewBusiness, let create {
                Text(L("You don't work in a business yet"))
                    .font(Theme.titleFont).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.center)
                Text(L("Choose a plan to set up your business. If you were invited, sign in with the email the team invited."))
                    .font(Theme.bodyFont).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                PMButton(L("Create my business"), systemImage: "sparkles", fullWidth: true, action: create)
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
        .task { await load() }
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
