//
//  HomeCards.swift
//  PawMiawNegocios
//
//  What stands above Home's board (web routes/provider.index.tsx): the setup
//  checklist "Tu espacio está al N%" (setup/setup-checklist.tsx), an invited
//  member's reminders (member-onboarding/member-reminders-card.tsx), visits
//  to relocate (locations/relocate-banner.tsx), and families' requests
//  waiting for an answer (requests/provider-requests.tsx `FamilyRequestsBanner`).
//

import SwiftUI

// MARK: - Setup checklist

struct HomeChecklistCard: View {
    let checklist: HomeChecklist
    let onChange: (HomeChecklist) -> Void

    @State private var open: Bool
    @State private var showHidden = false
    @State private var busy: String?

    /// Each business its own: folding one never folds another's.
    private static var openKey: String { "pawmiaw_negocios_setup_checklist_open.\(Workspace.shared.current?.clinicId ?? "")" }

    init(checklist: HomeChecklist, onChange: @escaping (HomeChecklist) -> Void) {
        self.checklist = checklist
        self.onChange = onChange
        _open = State(initialValue: UserDefaults.standard.string(forKey: Self.openKey) != "closed")
    }

    private var visible: [HomeChecklistItem] { (checklist.items ?? []).filter { $0.dismissed != true } }
    private var hidden: [HomeChecklistItem] { (checklist.items ?? []).filter { $0.dismissed == true } }

    var body: some View {
        let left = visible.filter { $0.done != true }.count
        let percent = checklist.percent ?? 0
        let foldedBinding = Binding<Bool>(
            get: { !open },
            set: { nextFolded in
                open = !nextFolded
                UserDefaults.standard.set(open ? "open" : "closed", forKey: Self.openKey)
            }
        )
        VStack(alignment: .leading, spacing: 0) {
            CardBandHeader(
                title: LF("Your workspace is %d%% ready", percent),
                icon: "sparkles",
                count: left > 0 ? left : nil,
                tone: Theme.aqua,
                folded: foldedBinding
            )
            if open {
                RowDivider(color: Theme.aqua)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(left == 1 ? L("1 thing left to make it work well.") : LF("%d things left to make it work well.", left))
                            .font(Theme.text(13.5, weight: .semibold))
                            .foregroundStyle(Theme.inkSoft)
                        Spacer(minLength: 8)
                        Text("\(percent)%")
                            .font(.brandHeading(14))
                            .monospacedDigit()
                            .foregroundStyle(Theme.blue)
                    }
                    ProgressBar(value: Double(percent) / 100, label: L("Setup progress"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { Rectangle().fill(Theme.wash(Theme.aqua, 8)) }
                RowDivider()
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(visible.enumerated()), id: \.element.id) { index, item in
                        if index > 0 { RowDivider() }
                        HomeChecklistRow(item: item, busy: busy == item.id) { dismiss(item.id, true) }
                    }
                }
                if !hidden.isEmpty {
                    RowDivider()
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { showHidden.toggle() }
                        } label: {
                            HStack(spacing: 6) {
                                Glyph("eye-off", size: 15)
                                Text(LF("Hidden (%d)", hidden.count))
                                Spacer(minLength: 8)
                                Glyph("chevron-down", size: 15).rotationEffect(.degrees(showHidden ? 180 : 0))
                            }
                            .font(Theme.text(13.5, weight: .semibold))
                            .foregroundStyle(Theme.inkSoft)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        if showHidden {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(hidden) { item in
                                    HStack(spacing: 8) {
                                        Text(HomeChecklistMeta.title(item.id)).font(Theme.text(13.5)).foregroundStyle(Theme.inkSoft).lineLimit(1)
                                        Spacer(minLength: 8)
                                        if busy == item.id {
                                            ProgressView().controlSize(.small)
                                        } else {
                                            PMButton(L("Show again"), variant: .link, size: .slim, tint: Theme.blue) { dismiss(item.id, false) }
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(fill: AnyShapeStyle(Theme.surface), accent: Theme.aqua, elevated: true)
    }

    private func dismiss(_ id: String, _ dismissed: Bool) {
        busy = id
        Task {
            defer { busy = nil }
            do {
                let updated: HomeChecklist = try await API.put("/provider-setup/checklist/\(id)", body: ["dismissed": dismissed])
                onChange(updated)
            } catch {
                Toast.error(error, fallback: L("Could not save. Try again."))
            }
        }
    }
}

/// Each checklist item's words (setup-checklist.tsx `ITEM_META`, `checklistWhy`) and where it is done.
enum HomeChecklistMeta {
    static func title(_ id: String) -> String {
        switch id {
        case "prices": L("Prices for your services")
        case "rooms": L("Rooms")
        case "team": L("Your team")
        case "online_booking": L("Online booking")
        case "policy": L("No-show and late-cancel policy")
        case "cash_drawer": L("Cash drawer")
        case "receipt": L("Receipt and legal details")
        case "credentials": L("Professional credentials")
        case "team_setup": L("Your team’s profiles")
        default: id
        }
    }

    /// The web's `ITEM_META` icon (Lucide).
    static func icon(_ id: String) -> String {
        switch id {
        case "prices": "badge-dollar-sign"
        case "rooms": "door-open"
        case "team": "users"
        case "online_booking": "calendar-check"
        case "policy": "circle-slash"
        case "cash_drawer": "wallet"
        case "receipt": "receipt-text"
        case "credentials": "id-card"
        case "team_setup": "user-check"
        default: "list-checks"
        }
    }

    static func action(_ item: HomeChecklistItem) -> String {
        if item.id == "credentials" && item.mine == false { return L("See the team") }
        switch item.id {
        case "prices": return L("Add prices")
        case "rooms": return L("Set up rooms")
        case "team": return L("Invite someone")
        case "online_booking": return L("Set it up")
        case "policy": return L("Set the policy")
        case "cash_drawer": return L("Set up the drawer")
        case "receipt": return L("Add details")
        case "credentials": return L("Add yours")
        case "team_setup": return L("See who")
        default: return L("Open@needs")
        }
    }

    /// Where the app does it, or nil when only the web does (the row says so).
    static func route(_ item: HomeChecklistItem) -> ProviderRoute? {
        switch item.id {
        case "rooms": .section(.rooms)
        case "team", "team_setup": .section(.staff)
        case "online_booking": .section(.availability)
        case "credentials": item.mine == false ? .section(.staff) : nil
        default: nil
        }
    }

    static func why(_ item: HomeChecklistItem) -> String {
        let count = item.count ?? 0
        if item.done == true {
            switch item.id {
            case "prices": return L("Every service you offer has a price.")
            case "rooms": return count == 1 ? L("1 room set up.") : (count > 0 ? LF("%d rooms set up.", count) : L("You don't use rooms."))
            case "team": return L("Your team is invited.")
            case "online_booking": return L("Families you work with can book online.")
            case "policy": return L("Your no-show and late-cancel policy is set.")
            case "cash_drawer": return L("Your cash drawer is ready.")
            case "receipt": return L("Receipts carry your footer and legal details.")
            case "credentials": return L("Your vets can sign prescriptions.")
            case "team_setup": return L("Everyone on your team has their signature and credentials.")
            default: return item.why ?? ""
            }
        }
        switch item.id {
        case "prices": return count == 1 ? L("1 service has no price: its bill asks for it before charging.") : LF("%d services have no price: their bills ask for it before charging.", count)
        case "rooms": return L("Add your rooms, or say you don't use them, so two visits never share one by accident.")
        case "team": return L("Invite the people who work with you, then set their days and hours.")
        case "online_booking": return L("Off: families you work with can't book from the app.")
        case "policy": return L("No fee yet for no-shows or late cancellations.")
        case "cash_drawer": return L("Its starting cash, and the difference that should warn you.")
        case "receipt": return L("Your tax id (RFC), tax regime and a receipt footer.")
        case "credentials":
            if count == 1 { return L("1 vet has no professional credential, so they can't sign prescriptions.") }
            return count > 0 ? LF("%d vets have no professional credential, so they can't sign prescriptions.", count) : L("Nobody on the team can sign prescriptions yet.")
        case "team_setup":
            let members = item.members ?? []
            func gap(_ kind: String) -> Int { members.filter { ($0.gaps ?? []).contains(kind) }.count }
            return [
                gap("signature") > 0 ? LF("%d without a signature", gap("signature")) : nil,
                gap("credential") > 0 ? LF("%d without a credential to prescribe", gap("credential")) : nil,
                gap("welcome") > 0 ? LF("%d yet to open their welcome", gap("welcome")) : nil,
            ].compactMap { $0 }.joined(separator: " · ")
        default: return item.why ?? ""
        }
    }
}

private struct HomeChecklistRow: View {
    let item: HomeChecklistItem
    let busy: Bool
    let dismiss: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(HomeActions.self) private var actions: HomeActions?

    var body: some View {
        let done = item.done == true
        let iconShape = RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous)
        let accent = done ? Hue.mint.color : Theme.aqua
        let why = HomeChecklistMeta.why(item)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 12) {
                Glyph(HomeChecklistMeta.icon(item.id), size: 16)
                    .foregroundStyle(Theme.inkStrong)
                    .frame(width: 34, height: 34)
                    .background(Theme.wash(accent, done ? 34 : 24), in: iconShape)
                    .overlay(iconShape.strokeBorder(Theme.mix(accent, 52, with: Theme.borderSoft), lineWidth: Theme.borderWidth))
                Text(HomeChecklistMeta.title(item.id))
                    .font(.brandHeading(15.5, relativeTo: .subheadline))
                    .foregroundStyle(Theme.inkStrong)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if done {
                    ZStack {
                        Circle().fill(Theme.blue)
                        Glyph("check", size: 13).foregroundStyle(Theme.onBlue)
                    }
                    .frame(width: 24, height: 24)
                    .accessibilityLabel(L("Done"))
                } else {
                    Circle()
                        .fill(Theme.surface)
                        .overlay(Circle().strokeBorder(Theme.borderStrong, lineWidth: Theme.borderWidth))
                        .frame(width: 24, height: 24)
                        .accessibilityHidden(true)
                }
            }

            if let text = why.nonEmpty {
                Text(text)
                    .font(Theme.text(13.5))
                    .foregroundStyle(Theme.inkSoft)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if done, let extra = extraLink {
                RouteLink(ProviderRoute.section(.staff)) {
                    PMButtonContent(title: extra, trailingIcon: "arrow-right", variant: .outline, size: .header)
                }
                .buttonStyle(.pm(.outline, size: .header))
            } else if !done {
                HStack(spacing: 8) {
                    if let sheet = HomeSetupSheet.forItem(item), let actions {
                        PMButton(HomeChecklistMeta.action(item), trailingIcon: "arrow-right", variant: .primary, size: .header) {
                            actions.sheet = .setup(sheet)
                        }
                    } else if let route = HomeChecklistMeta.route(item) {
                        RouteLink(route) {
                            PMButtonContent(title: HomeChecklistMeta.action(item), trailingIcon: "arrow-right", variant: .primary, size: .header)
                        }
                        .buttonStyle(.pm(.primary, size: .header))
                    } else {
                        PMButton(HomeChecklistMeta.action(item), trailingIcon: "external-link", variant: .primary, size: .header) {
                            openURL(APIConfig.webOrigin.appendingPathComponent("provider"))
                        }
                    }
                    PMButton(L("Not for me"), variant: .outline, size: .header, isWorking: busy, action: dismiss)
                        .accessibilityLabel(LF("Hide “%@”", HomeChecklistMeta.title(item.id)))
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Rectangle().fill(done ? AnyShapeStyle(Theme.rowGround(Hue.mint.color)) : AnyShapeStyle(Theme.surface))
        }
        .overlay(alignment: .leading) {
            if done { Rectangle().fill(Hue.mint.color).frame(width: 5) }
        }
    }

    /// Once done: where the team's days and profiles are set (web: "Fija sus días y horarios", "Ver el equipo").
    private var extraLink: String? {
        switch item.id {
        case "team": L("Set their days and hours")
        case "credentials", "team_setup": L("See the team")
        default: nil
        }
    }
}

// MARK: - An invited member's reminders

struct HomeRemindersCard: View {
    let reminders: [HomeMemberReminder]
    let onHidden: (String) -> Void
    @Environment(\.openURL) private var openURL
    @Environment(HomeActions.self) private var actions: HomeActions?
    @State private var busy: String?

    private func copy(_ reminder: HomeMemberReminder) -> (title: String, body: String, action: String, icon: String) {
        switch reminder.id {
        case "signature":
            return (L("Your signature is missing"), L("Adopt it once and prescriptions, records and discharges are signed with one tap."), L("Adopt my signature"), "file-pen-line")
        case "credential":
            let noun: String
            switch reminder.credentialType {
            case "cedula_profesional": noun = L("your cédula profesional")
            case "state_license": noun = L("your state license")
            default: noun = L("your professional license")
            }
            return (LF("Add %@ to prescribe", noun), L("Without it you can’t sign prescriptions here. Everything else works as usual."), L("Add it"), "id-card")
        default:
            return (L("Finish your welcome"), L("A few steps left: your profile, alerts and how you work."), L("Continue@welcome"), "sparkles")
        }
    }

    var body: some View {
        VStack(spacing: 12) {
            ForEach(reminders) { reminder in
                let copy = copy(reminder)
                let working = busy == reminder.id || (actions?.isBusy("welcome") ?? false)
                NoticeCard(
                    tone: .custom(Theme.mango),
                    title: copy.title,
                    message: copy.body,
                    icon: copy.icon,
                    look: .banner,
                    actionTitle: copy.action,
                    actionVariant: .primary,
                    actionIcon: "arrow-right",
                    isWorking: working,
                    onDismiss: busy == reminder.id ? nil : { hide(reminder.id) },
                    dismissLabel: LF("Hide “%@”", copy.title),
                    action: { resume(reminder.id) }
                )
                .disabled(working)
            }
        }
        .accessibilityLabel(L("Left for later"))
    }

    /// Each reminder opens the welcome at its step.
    private func resume(_ id: String) {
        let step: String? = id == "signature" ? "signature" : (id == "credential" ? "credentials" : nil)
        if let actions {
            actions.resumeWelcome(step: step)
            return
        }
        busy = id
        Task {
            defer { busy = nil }
            do {
                try await API.send("POST", "/provider-member-onboarding/resume", body: ["step": step])
                openURL(APIConfig.webOrigin.appendingPathComponent("provider"))
            } catch {
                Toast.error(error, fallback: L("Could not open it. Try again."))
            }
        }
    }

    private func hide(_ id: String) {
        busy = id
        Task {
            defer { busy = nil }
            do {
                try await API.send("PUT", "/provider-member-onboarding/reminders/\(id)", body: ["hidden": true])
                onHidden(id)
            } catch {
                Toast.error(error)
            }
        }
    }
}

// MARK: - Visits to relocate

struct HomeRelocateBanner: View {
    let visits: [HomeRelocationVisit]
    @Environment(HomeActions.self) private var actions: HomeActions?

    var body: some View {
        let places = visits.compactMap(\.locationName).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        NoticeCard(
            tone: .custom(Theme.mango),
            title: visits.count == 1 ? L("1 visit to relocate") : LF("%d visits to relocate", visits.count),
            count: visits.count,
            message: LF("%@ is paused by the plan. Move each visit to an open location or cancel it with a notice to the family.", places.joined(separator: ", ")),
            icon: "arrow-right-left",
            look: .banner,
            actionTitle: L("Open@needs"),
            actionVariant: .primary,
            actionIcon: "arrow-right",
            action: { actions?.route = .section(.relocate) }
        )
    }
}

// MARK: - Families' requests

struct HomeRequestsBanner: View {
    let requests: [HomeFamilyRequest]
    let online: HomeOnlineRequestList?
    @State private var reviewing = false

    var body: some View {
        let waiting = requests.filter { $0.displayStatus == "pending" }
        let accepted = waiting.filter { $0.familyAcceptedAt != nil }.count
        let onlineCount = online?.count ?? 0
        // The server's count holds the families' asks to move a booking too ("Cambio de hora").
        let asks = min(onlineCount, (online?.items ?? []).filter(\.isReschedule).count)
        let bookings = onlineCount - asks
        let total = waiting.count + onlineCount
        if total > 0 {
            let stayPart: String? = waiting.count > 0
                ? (waiting.count == 1 ? L("1 stay request waiting for your answer") : LF("%d stay requests waiting for your answer", waiting.count))
                : nil
            let bookingPart: String? = bookings > 0
                ? (bookings == 1 ? L("1 visit booked online to confirm") : LF("%d visits booked online to confirm", bookings))
                : nil
            let askPart: String? = asks > 0
                ? LP(asks, "%d change of time to answer", "%d changes of time to answer")
                : nil
            let acceptedPart: String? = accepted > 0
                ? (accepted == 1 ? L("1 family accepted the dates you proposed") : LF("%d families accepted the dates you proposed", accepted))
                : nil
            let more = [stayPart, bookingPart, askPart, acceptedPart].compactMap { $0 }.joined(separator: " · ")
            NoticeCard(
                tone: .custom(Theme.pink),
                title: L("Requests from families"),
                count: total,
                message: (more.nonEmpty.map { "\($0)." }) ?? L("Stays, home stays and programs asked for from the app."),
                icon: "mail-question-mark",
                look: .banner,
                actionTitle: L("Review requests"),
                actionVariant: .primary,
                actionIcon: "arrow-right",
                action: { reviewing = true }
            )
            .navigationDestination(isPresented: $reviewing) { HomeRequestsScreen() }
        }
    }
}

/// "Solicitudes de familias": hotel stays, daycare and home stays (the Stays module's list and sheets,
/// with the online bookings to confirm beside them) and programs, each answered here.
struct HomeRequestsScreen: View {
    var body: some View {
        PageScroll {
            ModuleHeader(icon: "mail-question-mark", title: L("Requests from families"),
                         subtitle: L("Confirm, propose other dates or decline. The family is told either way."), accent: Theme.aqua, storageKey: "requests")
            StaysRequestsView(held: [])
            HomeProgramRequests()
        }
        .providerPage(L("Requests from families"))
    }
}
