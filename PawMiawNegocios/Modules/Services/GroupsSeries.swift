//
//  GroupsSeries.swift
//  PawMiawNegocios
//
//  Around a group walk or class: the ones that repeat ("this one, or this and
//  every later one" when pets are added or it is cancelled), a session nobody
//  started on time, and the route the phone of whoever leads it is recording
//  (backend docs/flows/walks.md).
//

import SwiftUI

extension SvcSessionSeries {
    /// "Tue 5 Jan, Tue 12 Jan and 3 more".
    static func days(_ starts: [String]) -> String {
        let shown = starts.prefix(4).map { SvcTime.shortDay($0) }.joined(separator: ", ")
        return starts.count > 4 ? shown + " " + LF("and %@ more", String(starts.count - 4)) : shown
    }
}

extension SvcSessionDetail {
    /// Its day has come: before it nobody arrives and nothing starts.
    var dayHasCome: Bool {
        guard let start = DateText.parse(startsAt) else { return true }
        return DateText.calendar.startOfDay(for: start) <= Date()
    }

    /// Minutes past its start with pets to take out and nobody started; nil while it is on time.
    func lateMinutes(now: Date, after allowed: Int) -> Int? {
        guard active, !started, !staying.isEmpty, let start = DateText.parse(startsAt), let end = DateText.parse(endsAt) else { return nil }
        let minutes = Int(now.timeIntervalSince(start) / 60)
        // An earlier day's is a session that never happened, not a late one.
        guard minutes > allowed, now < end.addingTimeInterval(6 * 3600) else { return nil }
        return minutes
    }
}

/// "Late · 20 min": a session past its start that nobody started, in red.
struct SvcSessionLate: View {
    let session: SvcSessionDetail
    /// The page's clock (`tickingNow`), so it turns late while the page is open.
    let now: Date
    @ObservedObject private var recorder = SvcGroupWalkRecorder.shared

    var body: some View {
        if let minutes = session.lateMinutes(now: now, after: recorder.settings?.lateAfterMinutes ?? 15) {
            NoticeCard(tone: .problem, title: LF("Late · %d min", minutes),
                       message: session.arrived > 0 ? L("Some are here already: start with them, and the late ones join.") : L("Nobody has started it. Start it, change its time, or tell the families."))
        }
    }
}

extension View {
    /// Keeps `now` within half a minute while the view is on screen.
    func tickingNow(_ now: Binding<Date>) -> some View {
        task {
            while !Task.isCancelled {
                now.wrappedValue = Date()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }
}

/// The route this phone records for the walk, while a dog is out.
struct SvcSessionRecording: View {
    let session: SvcSessionDetail
    @ObservedObject private var recorder = SvcGroupWalkRecorder.shared

    var body: some View {
        if recorder.isRecording(session.id) {
            SvcRouteRecording(tracker: recorder.tracker)
        } else if recorder.canTakeUp(session) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Glyph("footprints", size: 16).padding(.top, 1)
                    Text(L("This phone isn’t recording the route."))
                }
                .font(Theme.text(14, weight: .semibold)).foregroundStyle(Theme.inkSoft)
                PMButton(L("Record the route on this phone"), systemImage: "radio", variant: .outline) { recorder.takeUp(session) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
        }
    }
}

/// Only this session, or this and every later one of its series.
struct SvcSeriesScopeField: View {
    let session: SvcSessionDetail
    let later: Int
    @Binding var scope: String

    var body: some View {
        FormChoices(options: [
            OptionCard("this", title: L("Only this one"), description: SvcTime.shortDay(session.startsAt), icon: "calendar"),
            OptionCard("following", title: L("This one and the later ones"), description: LP(later, "1 more after this", "%d more after this"), icon: "repeat"),
        ], selection: $scope)
    }
}

/// Cancelling a session, or it and the later ones of its series: each family is told once, with the reason.
struct SvcSessionCancelSheet: View {
    let session: SvcSessionDetail
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var scope = "this"
    @State private var reason = ""
    @State private var working = false
    @StateObject private var form = FormState()

    private var later: Int { session.laterInSeries ?? 0 }

    var body: some View {
        ProviderModal(title: LF("Cancel %@?", session.serviceLabel), subtitle: L("Every pet’s visit is cancelled and each family is told, with the reason."),
                      systemImage: "triangle-alert", accent: .pink, isDirty: !reason.isEmpty || scope != "this", form: form,
                      primaryTitle: scope == "following" ? LF("Cancel the %d sessions", later + 1) : L("Cancel the session"), primaryVariant: .destructive,
                      isWorking: working, cancelTitle: L("Keep it"), primaryIcon: "calendar-x-2", onPrimary: submit) {
            FormFlow {
                if later > 0 {
                    FormBlock(question: .when, title: L("Which ones?"), systemImage: "repeat", required: true) {
                        SvcSeriesScopeField(session: session, later: later, scope: $scope)
                    }
                }
                PMTextField(L("Why is it cancelled?"), text: $reason, key: "reason", form: form, multiline: true, required: true, lines: 2...5, icon: "notebook-pen")
            }
        }
        .presentationDetents(later > 0 ? [.large] : [.medium, .large])
    }

    private func submit() {
        guard form.check([("reason", reason.nonEmpty == nil ? L("Write the reason.") : nil)]) else { return }
        working = true
        Task {
            defer { working = false }
            do {
                var body: [String: Any?] = ["reason": reason.trimmingCharacters(in: .whitespacesAndNewlines)]
                if scope == "following" { body["scope"] = scope }
                let result: SvcSessionCancelResult = try await SvcAPI.send("POST", "/provider-sessions/\(session.id)/cancel", body: body)
                let told = result.notifiedFamilies ?? 0, count = result.cancelledSessions ?? 1
                let done = count > 1 ? LF("%d sessions cancelled.", count) : L("Session cancelled.")
                Toast.show(told > 0 ? done + " " + LP(told, "1 family was told.", "%d families were told.") : done)
                if let kept = result.keptSessions, !kept.isEmpty {
                    Toast.error(LF("Already under way, not cancelled: %@.", SvcSessionSeries.days(kept)))
                }
                announceDataChanged()
                dismiss()
                onDone()
            } catch {
                Toast.error(svcMessage(error))
            }
        }
    }
}

// MARK: - Run without signal, and handed over

/// This phone's queue for the workspace and the person signed in.
@MainActor func svcOutbox(_ workspace: Workspace, _ account: SessionStore) -> SvcOutbox {
    SvcOutbox.store(clinicId: workspace.current?.clinicId, userId: account.user?.id)
}

/// A group session as it is now: the server's, or today's copy on this phone with no signal — with the
/// presses still waiting here already on it. Its route goes on (or stops) with it.
@MainActor func svcReadSession(_ sessionId: String, workspace: Workspace, userId: String?) async throws -> SvcSessionDetail {
    let clinicId = workspace.current?.clinicId
    let outbox = SvcOutbox.store(clinicId: clinicId, userId: userId)
    var loaded: SvcSessionDetail
    do {
        loaded = try await API.get("/provider-sessions/\(sessionId)")
        SvcSessionCache.save(loaded, clinicId: clinicId, userId: userId)
    } catch let error as APIError where error.isOffline {
        guard let kept = SvcSessionCache.read(sessionId, clinicId: clinicId, userId: userId) else { throw error }
        loaded = kept
    }
    loaded = outbox.apply(loaded)
    await SvcGroupWalkRecorder.shared.read(loaded, workspace: workspace, userId: userId)
    return loaded
}

/// What of the session is still on this phone: how many presses wait for signal, and any the server refused.
struct SvcSessionPresses: View {
    let sessionId: String
    @ObservedObject var outbox: SvcOutbox
    @ObservedObject private var connectivity = SvcConnectivity.shared

    var body: some View {
        let key = SvcGroupWalkRecorder.key(sessionId)
        let waiting = outbox.waiting.filter { $0.itemId == key }, failed = outbox.failed.filter { $0.itemId == key }
        if !waiting.isEmpty || !failed.isEmpty || !connectivity.online {
            VStack(alignment: .leading, spacing: 8) {
                SvcOfflineBanner(online: connectivity.online, waiting: waiting.count, failed: failed.count, cachedAt: nil)
                ForEach(failed) { entry in
                    SvcOutboxRow(entry: entry, onRetry: { outbox.retry(entry.id) }, onDiscard: { outbox.discard(entry.id); announceDataChanged() })
                }
            }
        }
    }
}

/// A walk already out goes to someone else: they hear it, and from then on their phone draws the route.
struct SvcSessionHandoverSheet: View {
    let session: SvcSessionDetail
    let people: [SvcMember]
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var memberId = ""
    @State private var question: ClashQuestion?
    @State private var fitsLoaded = false
    @State private var working = false

    private var candidates: [SvcMember] { people.filter { $0.id != session.assignedMember?.id } }

    private func choices(_ people: [SvcMember]) -> some View {
        FormChoices(options: people.map { OptionCard($0.id, title: $0.shownName, description: $0.professionalTitle?.nonEmpty, icon: "user-round", hue: .teal) },
                    selection: Binding<String?>(get: { memberId.nonEmpty }, set: { memberId = $0 ?? "" }))
    }

    var body: some View {
        ProviderModal(title: L("Someone else takes over"), subtitle: L("The pets still out go on with them. The ones already home stay as they are."), systemImage: "user-round-cog", accent: .lavender,
                      isDirty: !memberId.isEmpty, primaryTitle: L("Hand it over"), isWorking: working, primaryIcon: "user-round-cog", onPrimary: { submit() }) {
            if candidates.isEmpty {
                FormNotice(message: L("Nobody else can take this visit."))
            } else {
                // Who does this service first, as in every choice of person.
                let groups = fitsLoaded ? StaffFit.sections(candidates, serviceId: session.serviceId, category: session.serviceCategory) : []
                if groups.isEmpty {
                    choices(candidates)
                } else {
                    ForEach(groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            FieldLabel(group.title)
                            choices(candidates.filter { group.values.contains($0.id) })
                        }
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .task { await StaffFit.load(); fitsLoaded = true }
        .clashQuestion($question)
    }

    private func submit(anyway: Bool = false) {
        guard !memberId.isEmpty else { Toast.error(L("Choose a person")); return }
        working = true
        Task {
            defer { working = false }
            do {
                var body: [String: Any?] = ["assignedOrganizationMemberId": memberId]
                if anyway { body["allowDoubleBooking"] = true }
                let _: SvcIgnored = try await SvcAPI.send("PATCH", "/provider-sessions/\(session.id)", body: body)
                Toast.show(LF("%@ takes it from here.", candidates.first { $0.id == memberId }?.shownName ?? "—"))
                announceDataChanged()
                dismiss()
                onDone()
            } catch {
                if svcCode(error) == "visit_conflict" {
                    question = ClashQuestion(message: svcMessage(error), changeTitle: L("Choose someone else"), anywayTitle: L("Hand it over anyway")) { submit(anyway: true) }
                    return
                }
                Toast.error(svcMessage(error))
            }
        }
    }
}
