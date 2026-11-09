//
//  RecordsVersions.swift
//  PawMiawNegocios
//
//  A signed record's versions (backend docs/e-signatures.md, "Signed
//  corrections"; record-versions.ts): version 1 as first signed and each
//  correction its author signed, oldest first, with who signed it, when and
//  whether the signature stands, what each correction changed ("Dose: 1 tablet
//  → ½ tablet"), each version's own verify page, and a kept version opened
//  read-only. Everyone reads the latest. A record signed before 9 Nov 2026 and
//  then corrected without a signature says so plainly: the version its
//  signature covers was not kept.
//

import SwiftUI

/// "Signed versions" on a signed record's page: the chain, oldest first, and "Showing version N".
struct RecordsVersionsCard: View {
    let record: RecordsRecord

    @State private var versions: [RecordsVersionEntry]?
    @State private var failed: String?
    @State private var opened: RecordsVersionTarget?

    /// Reloads when the record is signed again (a correction) or saved by someone else.
    private var reloadKey: String { "\(record.id)-\(record.signedVersion ?? 0)-\(record.revision ?? 0)" }

    var body: some View {
        SectionCard(L("Signed versions"), subtitle: L("Each signed version stays, with its own signature. Everyone reads the latest."), icon: "badge-check") {
            if let versions {
                if versions.isEmpty {
                    Text(L("No signature yet.")).font(Theme.text(14)).foregroundStyle(Theme.inkSoft).padding(16)
                } else {
                    list(versions)
                }
            } else if let failed {
                ErrorState(message: failed) { await load() }
            } else {
                LoadingState()
            }
        }
        .task(id: reloadKey) { await load() }
        .sheet(item: $opened) { target in
            RecordsVersionSheet(recordId: record.id, version: target.version, latest: target.latest)
        }
    }

    private func load() async {
        do {
            versions = try await RecordsAPI.versions(record.id)
            failed = nil
        } catch is CancellationError {
        } catch {
            if versions == nil { failed = errorText(error, fallback: L("The signed versions could not be loaded.")) }
        }
    }

    private func list(_ versions: [RecordsVersionEntry]) -> some View {
        let shown = versions.first { $0.isThis == true } ?? versions.first { $0.isCurrent } ?? versions.last
        let latest = versions.first { $0.isCurrent }?.version ?? versions.last?.version ?? 1
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(versions.enumerated()), id: \.element.id) { index, entry in
                if index > 0 { RowDivider() }
                row(entry, latest: latest)
            }
            if let shown {
                RowDivider()
                Text(LF("Showing version %d", shown.version))
                    .font(Theme.text(13, weight: .bold))
                    .foregroundStyle(Theme.inkSoft)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
            }
        }
    }

    private func row(_ entry: RecordsVersionEntry, latest: Int) -> some View {
        let valid = entry.status == "valid"
        let changes = entry.changes ?? []
        return HStack(alignment: .top, spacing: 12) {
            Glyph(valid ? "badge-check" : entry.status == "pending" ? "clock-3" : "circle-alert", size: 18)
                .foregroundStyle(valid ? ProviderState.done.color : Theme.inkSoft)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 8) {
                Text(RecordsText.versionLine(entry))
                    .font(Theme.text(14, weight: .semibold))
                    .foregroundStyle(Theme.inkStrong)
                    .fixedSize(horizontal: false, vertical: true)
                if entry.correctedUnsigned == true {
                    Text(RecordsText.notKeptNote)
                        .font(Theme.text(13))
                        .foregroundStyle(Theme.inkSoft)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !changes.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                            Text(RecordsText.changeLine(change))
                                .font(Theme.text(13))
                                .foregroundStyle(Theme.inkStrong)
                                .fixedSize(horizontal: false, vertical: true)
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
                }
                let url = entry.verifyUrl.flatMap(URL.init(string:))
                if (entry.isKept && !entry.isCurrent) || url != nil {
                    FlowLayout(spacing: 8) {
                        if entry.isKept && !entry.isCurrent {
                            PMButton(LF("See version %d", entry.version), systemImage: "file-text", variant: .outline, size: .slim) {
                                opened = RecordsVersionTarget(version: entry.version, latest: latest)
                            }
                        }
                        if let url {
                            Link(destination: url) {
                                HStack(spacing: 6) {
                                    Glyph("shield-check", size: 14)
                                    Text(L("Verify the signature"))
                                }
                            }
                            .buttonStyle(.pm(.outline, size: .slim))
                            .accessibilityHint(LF("Opens the verify page of version %d", entry.version))
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }
}

/// A version to open: its number and the latest one (what everyone reads).
struct RecordsVersionTarget: Identifiable, Hashable {
    let version: Int
    let latest: Int
    var id: Int { version }
}

/// One kept version as it was signed, read-only: what it said, who signed it and its own verify page.
struct RecordsVersionSheet: View {
    let recordId: String
    let version: Int
    let latest: Int

    @State private var document: RecordsVersionDocument?
    @State private var failed: String?

    var body: some View {
        ProviderModal(
            title: LF("Version %d", version),
            subtitle: document.map { doc in
                LF("Signed by %1$@ on %2$@", doc.signedByName?.nonEmpty ?? L("someone on the team"), RecordsText.fullDay(doc.signedAt))
            },
            systemImage: "file-clock",
            accent: .aqua,
            cancelTitle: L("Close")
        ) {
            if let document {
                content(document)
            } else if let failed {
                ErrorState(message: failed) { await load() }
            } else {
                LoadingState()
            }
        }
        .presentationDetents([.large])
        .task { await load() }
    }

    private func load() async {
        do {
            document = try await RecordsAPI.version(recordId, version)
            failed = nil
        } catch is CancellationError {
        } catch {
            failed = errorText(error, fallback: L("This version could not be loaded."))
        }
    }

    @ViewBuilder
    private func content(_ doc: RecordsVersionDocument) -> some View {
        NoticeCard(
            tone: .info,
            title: doc.current == true
                ? L("This is the version everyone reads.")
                : LF("An earlier version, as it was signed. Everyone reads version %d.", latest)
        )

        VStack(alignment: .leading, spacing: 0) {
            RecordsLabelledRow(label: L("Title"), value: doc.title?.nonEmpty ?? doc.kind.label)
            RowDivider()
            RecordsLabelledRow(label: L("Type"), value: doc.kind.label)
            RowDivider()
            RecordsLabelledRow(label: L("Date"), value: RecordsText.longDate(doc.eventAt))
            if doc.followUpAt?.nonEmpty != nil {
                RowDivider()
                RecordsLabelledRow(label: doc.kind.hasNextDose ? L("Next dose") : L("Follow-up date"), value: RecordsText.longDate(doc.followUpAt))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 2)
        .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: 1))

        if let summary = doc.summary?.nonEmpty {
            RecordsNoteBlock(title: L("For the family"), audience: L("As signed"), systemImage: "eye", tone: Theme.aqua, text: summary)
        }
        if let details = doc.details?.nonEmpty {
            RecordsNoteBlock(title: L("Clinical notes"), audience: L("As signed"), systemImage: "stethoscope", tone: Theme.blue, text: details)
        }

        let rows = RecordsPayload.rows(payload: doc.payload, kind: doc.kind)
        if !rows.isEmpty {
            ModalSection(title: L("Record details"), subtitle: doc.kind.label, systemImage: "file-text") {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                        if index > 0 { RowDivider() }
                        RecordsLabelledRow(label: row.label, value: row.value)
                    }
                }
            }
        }

        if let name = doc.signedByName?.nonEmpty {
            RecordsSignature(name: name, day: RecordsText.fullDay(doc.signedAt) + " · " + LF("version %d", doc.version))
        }
        if let url = doc.verifyUrl.flatMap(URL.init(string:)) {
            Link(destination: url) {
                HStack(spacing: 6) {
                    Glyph("shield-check", size: 16)
                    Text(L("Verify the signature"))
                }
            }
            .buttonStyle(.pm(.outline, size: .compact))
        }
    }
}
