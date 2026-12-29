//
//  TeamLeaveGuard.swift
//  PawMiawNegocios
//
//  "¿Salir sin guardar?" (web: the blocker on routes/provider.settings.tsx
//  and provider.availability.tsx): while a page has changes that aren't
//  saved, its back button asks first, in the app's sheet, and the swipe back
//  waits. Every `TeamSaveSection` says by its title when it has unsaved
//  changes (`TeamUnsavedKey`), so a page knows which parts would be lost.
//

import SwiftUI

/// The titles of the save-in-place cards on a page that have unsaved changes.
struct TeamUnsavedKey: PreferenceKey {
    static let defaultValue: [String] = []
    static func reduce(value: inout [String], nextValue: () -> [String]) {
        value += nextValue()
    }
}

struct TeamUnsavedChange: Equatable {
    let message: String
    let icon: String
}

/// Stands for one open page with edits. Only the page holds it, so it goes when the page is
/// removed, not when another page covers it (`onDisappear` runs then too).
final class TeamEditor {}

/// What the open pages haven't saved, oldest first: one can be open on top of another.
struct TeamUnsavedEdits {
    private struct Entry {
        weak var editor: TeamEditor?
        var change: TeamUnsavedChange
    }

    private var entries: [Entry] = []

    /// Everything that would be lost, or nil when nothing would.
    var pending: TeamUnsavedChange? {
        let open = entries.filter { $0.editor != nil }.map(\.change)
        guard let last = open.last else { return nil }
        return TeamUnsavedChange(message: open.map(\.message).joined(separator: " "), icon: last.icon)
    }

    mutating func report(_ editor: TeamEditor, _ change: TeamUnsavedChange?) {
        entries.removeAll { $0.editor == nil || (change == nil && $0.editor === editor) }
        guard let change else { return }
        if let index = entries.firstIndex(where: { $0.editor === editor }) {
            entries[index].change = change
        } else {
            entries.append(Entry(editor: editor, change: change))
        }
    }

    mutating func clear() { entries = [] }
}

private struct TeamUnsavedChangeKey: EnvironmentKey {
    static let defaultValue: (TeamEditor, TeamUnsavedChange?) -> Void = { _, _ in }
}

private struct PendingTeamChangeKey: EnvironmentKey {
    static let defaultValue: () -> TeamUnsavedChange? = { nil }
}

private struct LeaveTeamEditorKey: EnvironmentKey {
    static let defaultValue: (@escaping () -> Void) -> Void = { action in action() }
}

extension EnvironmentValues {
    var reportTeamUnsavedChange: (TeamEditor, TeamUnsavedChange?) -> Void {
        get { self[TeamUnsavedChangeKey.self] }
        set { self[TeamUnsavedChangeKey.self] = newValue }
    }

    /// What the open pages haven't saved, as the shell knows it.
    var pendingTeamChange: () -> TeamUnsavedChange? {
        get { self[PendingTeamChangeKey.self] }
        set { self[PendingTeamChangeKey.self] = newValue }
    }

    /// Runs the action, asking first when it would lose unsaved changes.
    var leaveTeamEditor: (@escaping () -> Void) -> Void {
        get { self[LeaveTeamEditorKey.self] }
        set { self[LeaveTeamEditorKey.self] = newValue }
    }
}

/// An action waiting for "Leave without saving?".
struct PendingTeamLeave: Identifiable {
    let id = UUID()
    let change: TeamUnsavedChange
    let action: () -> Void
}

extension View {
    func asksToLeave(_ pending: Binding<PendingTeamLeave?>) -> some View {
        sheet(item: pending) { leave in
            ConfirmSheet(title: L("Leave without saving?"), message: leave.change.message,
                         confirmTitle: L("Leave without saving"), destructive: true,
                         cancelTitle: L("Keep editing"), icon: leave.change.icon) { _ in
                leave.action()
            }
        }
    }
}

/// For a sheet with its own navigation: the shell can't ask over an open sheet, so its pages ask here.
struct TeamLeaveInSheet: ViewModifier {
    @Environment(\.pendingTeamChange) private var pendingChange
    @State private var pending: PendingTeamLeave?

    func body(content: Content) -> some View {
        content
            .environment(\.leaveTeamEditor) { action in
                if let change = pendingChange() { pending = PendingTeamLeave(change: change, action: action) }
                else { action() }
            }
            .asksToLeave($pending)
    }
}

/// While `dirty`, the back button of a pushed page asks before leaving:
/// `.modifier(TeamLeaveGuard(dirty: …, message: …))`.
struct TeamLeaveGuard: ViewModifier {
    let dirty: Bool
    let message: String
    /// Availability asks with its clock (web `ProviderConfirmModal`, Clock3); Settings with the triangle.
    var systemImage: String? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.reportTeamUnsavedChange) private var report
    @State private var editor = TeamEditor()
    @State private var asking = false
    @State private var leaving = false

    @Environment(\.menuStripEdge) private var stripEdge
    private var guarding: Bool { dirty && isPresented }
    private var unsaved: TeamUnsavedChange? {
        dirty ? TeamUnsavedChange(message: message, icon: systemImage ?? "triangle-alert") : nil
    }

    func body(content: Content) -> some View {
        content
            .onChange(of: unsaved, initial: true) { _, change in report(editor, change) }
            .navigationBarBackButtonHidden(guarding)
            .toolbar {
                if guarding {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { asking = true } label: {
                            HStack(spacing: 4) {
                                Glyph("chevron-left", size: 20)
                                // Upright in a closed folding phone's strip: only the arrow fits.
                                if stripEdge == nil { Text(L("Back")) }
                            }
                        }
                        .accessibilityLabel(L("Back"))
                    }
                }
            }
            .sheet(isPresented: $asking, onDismiss: {
                if leaving {
                    leaving = false
                    report(editor, nil)
                    dismiss()
                }
            }) {
                ConfirmSheet(
                    title: L("Leave without saving?"),
                    message: message,
                    confirmTitle: L("Leave without saving"),
                    destructive: true,
                    cancelTitle: L("Keep editing"),
                    icon: systemImage ?? "triangle-alert"
                ) { _ in
                    leaving = true
                }
            }
    }
}
