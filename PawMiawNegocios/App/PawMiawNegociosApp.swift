//
//  PawMiawNegociosApp.swift
//  PawMiawNegocios
//
//  PawMiaw Negocios: the business workspace (the web's /provider) as a
//  native app, against the same backend.
//

import SwiftUI

@main
struct PawMiawNegociosApp: App {
    @StateObject private var localization = LocalizationManager.shared
    @StateObject private var session = SessionStore()
    @StateObject private var workspace = Workspace.shared
    /// As on the web: light unless the person chose dark (the account menu); it doesn't follow the system.
    @AppStorage("pawmiaw.negocios.theme") private var theme = "light"

    init() {
        BrandFonts.registerAll()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(localization)
                .environmentObject(session)
                .environmentObject(workspace)
                .environment(\.locale, localization.locale)
                .id(localization.currentLanguage.rawValue)
                .tint(Theme.blue)
                .preferredColorScheme(theme == "dark" ? .dark : .light)
                .toastHost()
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var session: SessionStore
    @EnvironmentObject private var workspace: Workspace

    var body: some View {
        Group {
            switch session.phase {
            case .checking:
                SplashView()
            case .signedOut:
                SignInView()
            case .signedIn:
                WorkspaceGate()
            }
        }
        .task { await session.revalidate() }
        .onChange(of: session.phase) { _, phase in
            if case .signedOut = phase { workspace.reset() }
        }
    }
}

struct SplashView: View {
    var body: some View {
        VStack(spacing: 16) {
            Image("BusinessMark").resizable().scaledToFit().frame(width: 96, height: 96)
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            ProgressView().tint(Theme.blue)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.canvas.ignoresSafeArea())
    }
}

/// Signed in: which business, then the workspace.
struct WorkspaceGate: View {
    @EnvironmentObject private var workspace: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.scenePhase) private var scenePhase
    /// The app went to the background (not just inactive: Control Center, Face ID, an alert).
    @State private var wasInBackground = false

    var body: some View {
        Group {
            switch workspace.phase {
            case .idle, .loading:
                SplashView()
            case .none:
                NoWorkspaceView()
            case .choosing:
                WorkspaceChooserView()
            case .failed(let message):
                VStack {
                    ErrorState(message: message) { await workspace.load() }
                    PMButton(L("Sign out"), variant: .outline, size: .compact) { Task { await session.signOut() } }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas.ignoresSafeArea())
            case .ready:
                // As on the web: the plan first, then setup. A paused business opens no tools,
                // only why and what to do (owners and admins may read it).
                if let current = workspace.current, workspace.isLocked, !workspace.readOnly {
                    WorkspacePausedView(workspace: current)
                } else if let current = workspace.current, !workspace.isLocked, current.setupCompletedAt == nil {
                    WorkspaceSetupView(workspace: current)
                } else {
                    AppShell()
                }
            }
        }
        .task { if workspace.phase == .idle { await workspace.load() } }
        // A plan can pause or reopen while the app was away: look again on coming back from
        // the background, never on every inactive → active (Control Center, Face ID, alerts).
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                wasInBackground = true
            case .active:
                guard wasInBackground else { return }
                wasInBackground = false
                if workspace.phase == .ready { Task { await workspace.refresh() } }
            default:
                break
            }
        }
    }
}

/// The whole workspace while its setup isn't done (web: the shell shows
/// `ProviderActivationPanel` in place of every page). Setup is on the web.
struct WorkspaceSetupView: View {
    let workspace: ProviderWorkspace
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.openURL) private var openURL

    var body: some View {
        PageScroll(refresh: { await store.load() }) {
            Image("Wordmark").resizable().scaledToFit().frame(height: 28).frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Card(padding: 20) {
                HStack(spacing: 12) {
                    IconBadge(icon: "wrench", accent: Theme.blue, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Finish setting up your workspace"))
                            .font(.brandHeading(22, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
                        Text(workspace.name).font(.brandText(14, weight: .medium)).foregroundStyle(Theme.inkSoft)
                    }
                }
                Text(L("Your business details, hours and services are set up on the web. Home opens here once they are done."))
                    .font(.brandText(15)).foregroundStyle(Theme.inkSoft)
                PMButton(L("Open setup on the web"), systemImage: "external-link", fullWidth: true) {
                    openURL(APIConfig.webOrigin.appendingPathComponent("provider"))
                }
                PMButton(L("I already did: check again"), variant: .outline, fullWidth: true) { Task { await store.load() } }
            }
            if store.workspaces.count > 1 {
                PMButton(L("Choose another business"), systemImage: "arrow-left-right", variant: .outline, fullWidth: true) { store.leaveToChooser() }
            }
            PMButton(L("Sign out"), systemImage: "log-out", variant: .outline, fullWidth: true) { Task { await session.signOut() } }
        }
    }
}

/// A business its plan paused (PawMiawIos docs/provider-plan-lifecycle-audit.md §3.2):
/// whoever manages the plan reads what happened and the way to reopen it (paid on the
/// web, or Stripe's page for the bill owed); owners and admins may read it meanwhile;
/// everyone else learns it is paused, that their work is saved, and who can fix it.
struct WorkspacePausedView: View {
    let workspace: ProviderWorkspace
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.openURL) private var openURL
    @State private var paying = false
    @State private var checking = false
    @State private var ownerName: String?

    private var manages: Bool { WorkspaceAccess.managesPlan(workspace) }
    private var reason: String? { WorkspaceAccess.reason(workspace) }
    /// An older server (no `access`): the old locked screen, as the web and Android keep it.
    /// It refuses a paused business's reads and has no Pay now, so neither is offered.
    private var legacy: Bool { !WorkspaceAccess.knowsAccess(workspace) }

    var body: some View {
        PageScroll(refresh: { await store.load() }) {
            Image("Wordmark").resizable().scaledToFit().frame(height: 28).frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            Card(padding: 20) {
                let words = legacy ? legacyWords : manages ? WorkspaceAccess.lockedWords(workspace) : memberWords
                HStack(spacing: 12) {
                    IconBadge(icon: legacy ? "lock" : manages && reason == "payment_failed" ? "credit-card" : "circle-pause",
                              accent: legacy || (manages && reason == "never_paid") ? Theme.blue : Theme.mango, size: 44)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(words.title)
                            .font(.brandHeading(22, relativeTo: .title2)).foregroundStyle(Theme.inkStrong)
                        Text(workspace.name).font(.brandText(14, weight: .medium)).foregroundStyle(Theme.inkSoft)
                    }
                }
                Text(words.text).font(.brandText(15)).foregroundStyle(Theme.inkSoft)
                if legacy {
                    PMButton(L("Open the plan on the web"), systemImage: "external-link", fullWidth: true) { openURL(WorkspaceAccess.billingURL) }
                } else if manages {
                    planButton
                }
                PMButton(manages || legacy ? L("I already did: check again") : L("Check again"), variant: .outline, fullWidth: true, isWorking: checking) {
                    checking = true
                    Task { await store.load(); checking = false }
                }
                if WorkspaceAccess.mayReadWhileLocked(workspace) {
                    PMButton(L("See it read-only"), systemImage: "eye", variant: .outline, fullWidth: true) { store.enterReadOnly() }
                }
            }
            if store.workspaces.count > 1 {
                PMButton(L("Choose another business"), systemImage: "arrow-left-right", variant: .outline, fullWidth: true) { store.leaveToChooser() }
            }
            PMButton(L("Sign out"), systemImage: "log-out", variant: .outline, fullWidth: true) { Task { await session.signOut() } }
        }
        .task(id: workspace.clinicId) { await loadOwner() }
    }

    /// The locked screen from before `access` (an older server).
    private var legacyWords: (title: String, text: String) {
        (workspace.billingStatus == "trialing" ? L("Trial ended") : L("Activation needed"),
         L("Provider tools are paused until billing is connected. Plans are chosen on the web."))
    }

    /// For the team: paused, their work is saved, and who can fix it. Never "almost ready".
    private var memberWords: (title: String, text: String) {
        (LF("%@ is paused", workspace.name),
         ownerName.map { LF("%1$@’s plan needs attention from %2$@. Your work is saved and comes back as soon as it’s resolved.", workspace.name, $0) }
            ?? LF("%@’s plan needs attention from its owner. Your work is saved and comes back as soon as it’s resolved.", workspace.name))
    }

    @ViewBuilder private var planButton: some View {
        if reason == "payment_failed" {
            PMButton(L("Pay now"), systemImage: "credit-card", fullWidth: true, isWorking: paying) {
                paying = true
                Task { await WorkspaceAccess.payNow(openURL); paying = false }
            }
        } else if reason == "never_paid" {
            PMButton(L("Open the plan on the web"), systemImage: "external-link", fullWidth: true) { openURL(WorkspaceAccess.billingURL) }
        } else {
            PMButton(L("Choose a plan"), systemImage: "external-link", fullWidth: true) { openURL(WorkspaceAccess.billingURL) }
        }
    }

    /// The owner's name, when the person may read the team (an admin); others read "its owner".
    private func loadOwner() async {
        guard !manages, WorkspaceAccess.mayReadWhileLocked(workspace) else { return }
        let members: [TeamMember]? = try? await API.get("/provider-workspaces/\(workspace.clinicId)/members")
        ownerName = members?.first(where: { $0.roleKey == "owner" })?.shownName
    }
}
