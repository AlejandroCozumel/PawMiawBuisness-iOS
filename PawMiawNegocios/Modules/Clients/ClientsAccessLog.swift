//
//  ClientsAccessLog.swift
//  PawMiawNegocios
//
//  "Who opened this history" (docs/patient-access.md in PawMiawIos), folded
//  on the chart's Details for owners and admins: each person, when, where in
//  the app and why they could. Twenty at a time, newest first. Never on the
//  history opened from a visit, which is only read.
//

import SwiftUI

struct ClientsAccessLogCard: View {
    let clientId: String
    let petId: String

    @State private var open = false
    @State private var items: [ClientsAccessEntry] = []
    @State private var cursor: String?
    @State private var loaded = false
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { open.toggle() }
                if open && !loaded { Task { await load(more: false) } }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    Glyph("eye", size: 16)
                        .foregroundStyle(Theme.blue)
                        .frame(width: 36, height: 36)
                        .background(Theme.wash(Theme.aqua, 18), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Who opened this history")).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.leading)
                        Text(L("Only the owner and admins see this.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 8)
                    Glyph("chevron-down", size: 16).foregroundStyle(Theme.inkSoft).rotationEffect(.degrees(open ? 180 : 0)).padding(.top, 4)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityValue(open ? L("Open@folded") : L("Closed@folded"))
            if open {
                RowDivider()
                content
            }
        }
        .clientsChartBox()
    }

    @ViewBuilder
    private var content: some View {
        if items.isEmpty {
            if let error, !loading {
                ErrorState(message: error) { await load(more: false) }.padding(16)
            } else if loaded && !loading {
                Text(L("Nobody has opened it since this log started."))
                    .font(Theme.text(14)).foregroundStyle(Theme.inkSoft).multilineTextAlignment(.center)
                    .padding(16).frame(maxWidth: .infinity)
            } else {
                ProgressView().tint(Theme.blue).padding(16).frame(maxWidth: .infinity)
            }
        } else {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { RowDivider() }
                row(entry)
            }
            if cursor != nil || error != nil {
                RowDivider()
                VStack(spacing: 8) {
                    if let error { Text(error).font(Theme.text(14)).foregroundStyle(Theme.destructive).multilineTextAlignment(.center) }
                    PMButton(error == nil ? L("Show more") : L("Try again"), variant: .outline, size: .compact, isWorking: loading) { Task { await load(more: cursor != nil) } }
                }
                .padding(12)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func row(_ entry: ClientsAccessEntry) -> some View {
        // Someone who left keeps the name they had.
        let name = entry.name?.nonEmpty ?? (entry.memberId == nil ? L("Someone no longer on the team") : L("Unnamed"))
        return VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name)
                    .font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Spacer(minLength: 8)
                Text(DateText.dayTime(entry.openedAt)).font(Theme.text(12)).monospacedDigit().foregroundStyle(Theme.inkSoft)
            }
            Text([TeamRole.label(entry.role), ClientsAccessText.source(entry.source), ClientsAccessText.reason(entry.reason)].compactMap { $0?.nonEmpty }.joined(separator: " · "))
                .font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func load(more: Bool) async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        do {
            let page: ClientsAccessPage = try await API.get("/provider-clients/\(clientId)/pets/\(petId)/access-log", query: ["limit": "20", "cursor": more ? cursor : nil])
            let known = Set(more ? items.map(\.id) : [])
            items = (more ? items : []) + page.items.filter { !known.contains($0.id) }
            cursor = page.nextCursor
            error = nil
            loaded = true
        } catch is CancellationError {
        } catch {
            self.error = errorText(error)
        }
    }
}

/// The log's words.
enum ClientsAccessText {
    static func source(_ source: String?) -> String? {
        switch source {
        case "chart": L("Chart")
        case "record": L("A record")
        case "file": L("A file")
        case "olfato": "Olfato AI"
        default: nil
        }
    }

    static func reason(_ reason: String?) -> String? {
        switch reason {
        case "all": L("Sees every patient")
        case "own": L("One of their clients")
        case "care": L("In their care")
        case "work": L("Their record or their work")
        default: nil
        }
    }
}
