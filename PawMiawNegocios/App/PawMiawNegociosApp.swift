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
    @UIApplicationDelegateAdaptor(AppOrientation.self) private var orientation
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
                // "Your plan is full" (PlanLimitSheet), over any sheet.
                .planLimitHost()
                // Back from Google's sign-in page.
                .onOpenURL { _ = SocialSignIn.handle($0) }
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
            if case .signedOut = phase { workspace.reset(); OnboardDrafts.clearAll() }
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
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.canvas.ignoresSafeArea())
            case .ready:
                // As on the web: the plan first, then setup. A business that never paid shows
                // whoever manages the plan the plans; a paused one opens no tools, only why and
                // what to do (owners and admins may read it); once paid, the setup steps.
                if let current = workspace.current, workspace.isLocked, !workspace.readOnly {
                    if WorkspaceAccess.knowsAccess(current), WorkspaceAccess.reason(current) == "never_paid", WorkspaceAccess.managesPlan(current) {
                        OnboardPlansScreen(workspace: current)
                    } else {
                        WorkspacePausedView(workspace: current)
                    }
                } else if let current = workspace.current, !workspace.isLocked, current.setupCompletedAt == nil {
                    OnboardSetupView(workspace: current)
                        .id(current.clinicId)
                } else {
                    AppShell()
                        .id(workspace.current?.clinicId)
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
                // A plan in trouble asks Stripe first (back from its page, a payment may be in).
                if workspace.phase == .ready {
                    Task {
                        if WorkspaceAccess.inTrouble(workspace.current) { await WorkspaceAccess.askStore() }
                        await workspace.refresh()
                    }
                } else if workspace.phase == .none {
                    Task { await workspace.load(showLoading: false) }
                }
            default:
                break
            }
        }
    }
}

/// A business its plan paused (PawMiawIos docs/provider-plan-lifecycle-audit.md §3.2):
/// whoever manages the plan reads what happened and the way to reopen it (the plans, the
/// store's page, or Stripe's for the bill owed); owners and admins may read it meanwhile;
/// everyone else learns it is paused, that their work is saved, and who can fix it.
struct WorkspacePausedView: View {
    let workspace: ProviderWorkspace
    @EnvironmentObject private var store: Workspace
    @EnvironmentObject private var session: SessionStore
    @Environment(\.openURL) private var openURL
    @State private var paying = false
    @State private var checking = false
    @State private var ownerName: String?
    @State private var choosingPlan = false
    @State private var updatingCard = false
    @State private var choosingFree = false

    private var manages: Bool { WorkspaceAccess.managesPlan(workspace) }
    /// "Continue on Free": the owner, once a plan or trial ended (never before a first plan).
    private var offersFree: Bool { !legacy && workspace.role == "owner" && reason != nil && reason != "never_paid" }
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
                    PMButton(L("Choose a plan"), systemImage: "sparkles", fullWidth: true) { choosingPlan = true }
                } else if manages {
                    planButton
                }
                if offersFree {
                    PMButton(L("Continue on Free"), systemImage: "leaf", variant: .outline, fullWidth: true) { choosingFree = true }
                }
                PMButton(manages || legacy ? L("I already did: check again") : L("Check again"), variant: .outline, fullWidth: true, isWorking: checking) {
                    checking = true
                    // Stripe first, so a payment its webhook hasn't brought yet opens the business now.
                    Task { if !legacy { await WorkspaceAccess.askStore() }; await store.load(); checking = false }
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
        .sheet(isPresented: $choosingPlan) {
            OnboardPlansScreen(workspace: workspace, onClose: { _ in choosingPlan = false }).presentationSizing(.page)
        }
        .sheet(isPresented: $choosingFree) {
            WorkspaceFreePlanSheet(workspace: workspace) { await store.load() }
        }
    }

    /// The locked screen from before `access` (an older server).
    private var legacyWords: (title: String, text: String) {
        (workspace.billingStatus == "trialing" ? L("Trial ended") : L("Activation needed"),
         L("Provider tools are paused until the business has a plan."))
    }

    /// For the team: paused, their work is saved, and who can fix it. Never "almost ready".
    private var memberWords: (title: String, text: String) {
        (LF("%@ is paused", workspace.name),
         ownerName.map { LF("%1$@’s plan needs attention from %2$@. Your work is saved and comes back as soon as it’s resolved.", workspace.name, $0) }
            ?? LF("%@’s plan needs attention from its owner. Your work is saved and comes back as soon as it’s resolved.", workspace.name))
    }

    @ViewBuilder private var planButton: some View {
        if reason == "payment_failed", !WorkspaceAccess.onStripe(workspace) {
            if WorkspaceAccess.onAppStore(workspace) {
                PMButton(L("Open the App Store"), systemImage: "smartphone", fullWidth: true) { PlanPurchase.manage() }
            }
        } else if reason == "payment_failed" {
            // A new card pays the bill and the renewals; paying the bill alone keeps the old card on file.
            PMButton(L("Update card and pay"), systemImage: "credit-card", fullWidth: true, isWorking: updatingCard) {
                updatingCard = true
                Task {
                    if !(await WorkspaceAccess.updateCard(openURL)) { choosingPlan = !WorkspaceAccess.isOpen(store.current ?? workspace) }
                    updatingCard = false
                }
            }
            PMButton(L("Pay the bill owed"), systemImage: "receipt", variant: .outline, fullWidth: true, isWorking: paying) {
                paying = true
                Task {
                    if await WorkspaceAccess.payNow(openURL) { choosingPlan = !WorkspaceAccess.isOpen(store.current ?? workspace) }
                    paying = false
                }
            }
        } else {
            // The plans, in the app (OnboardPlansScreen).
            PMButton(L("Choose a plan"), systemImage: "sparkles", fullWidth: true) { choosingPlan = true }
        }
    }

    /// The owner's name, when the person may read the team (an admin); others read "its owner".
    private func loadOwner() async {
        guard !manages, WorkspaceAccess.mayReadWhileLocked(workspace) else { return }
        let members: [TeamMember]? = try? await API.get("/provider-workspaces/\(workspace.clinicId)/members")
        ownerName = members?.first(where: { $0.roleKey == "owner" })?.shownName
    }
}
