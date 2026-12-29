//
//  SetupReady.swift
//  PawMiawNegocios
//
//  After setup's last save: "Veterinaria Sol is ready" and three things that help
//  on day one. Each opens the workspace right at that place; "Go to Home" just
//  opens it. The gate opens the workspace once it is read again, so it is read
//  here and not when setup ends.
//

import SwiftUI

/// Where the workspace opens after setup: taken once by the screen it names.
@MainActor
enum SetupArrival {
    enum Place { case client, team, prices, stayPrices, visit }
    private static var place: Place?

    static func open(_ next: Place?) { place = next }

    /// The section the workspace opens on, when something was asked for.
    static var section: ProviderSection? {
        switch place {
        case .client: .clients
        case .team: .staff
        case .prices, .visit: .home
        case .stayPrices: .stays
        case nil: nil
        }
    }

    /// True for the screen that shows what was asked, and only once.
    static func take(_ asked: Place) -> Bool {
        guard place == asked else { return false }
        place = nil
        return true
    }
}

extension OnboardSetupModel {
    /// Something ticked has no price yet.
    var hasUnpriced: Bool { state?.offeredServices.contains { ($0.priceAmount ?? 0) <= 0 } ?? false }
    /// A hotel or a daycare and nothing else: its prices are its rooms’, in Stays.
    var staysOnly: Bool {
        let kinds = state?.business?.enabledCategories ?? []
        return !kinds.isEmpty && kinds.allSatisfy(Self.stayOnly.contains)
    }
}

struct OnboardReadyPage: View {
    let name: String
    let unpriced: Bool
    let staysOnly: Bool
    @EnvironmentObject private var store: Workspace
    /// Which of the ways in is opening.
    @State private var opening: String?

    var body: some View {
        ProviderModal(title: LF("%@ is ready", name), primaryTitle: L("Go to Home"), isWorking: opening == "home", primaryDisabled: opening != nil,
                      showsCancel: false, onPrimary: { open(nil, "home") }) {
            VStack(alignment: .leading, spacing: 16) {
                IconBadge(icon: "party-popper", accent: Theme.lime, size: 72, iconSize: 32, ink: .strong, washPercent: 45)
                OnboardLine(L("Three things that help on day one:"))
                FilledGrid(minimum: 260, fills: true) {
                    tile("client", .client, L("Add your first client"), "user-plus", .sky)
                    tile("team", .team, L("Invite your team"), "users-round", .lavender)
                    if staysOnly {
                        tile("stayPrices", .stayPrices, L("Set your stay prices"), "badge-dollar-sign", .peach)
                    } else if unpriced {
                        tile("prices", .prices, L("Set your prices"), "badge-dollar-sign", .peach)
                    } else {
                        tile("visit", .visit, L("Book a visit"), "calendar-plus", .butter)
                    }
                }
            }
            .padding(.top, 8)
        }
        .environment(\.modalAsPage, true)
    }

    private func tile(_ id: String, _ place: SetupArrival.Place, _ title: String, _ icon: String, _ hue: Hue) -> some View {
        OnboardTile(title: title, icon: icon, hue: hue, isWorking: opening == id) { open(place, id) }.disabled(opening != nil)
    }

    private func open(_ place: SetupArrival.Place?, _ id: String) {
        opening = id
        SetupArrival.open(place)
        Task {
            await store.refresh()
            announceDataChanged()
            // Not read (no signal): still here, and it can be pressed again.
            if store.current?.setupCompletedAt == nil { Toast.error(L("We couldn’t open your business. Try again.")) }
            opening = nil
        }
    }
}

/// A big way in: its mark, what it does and an arrow.
struct OnboardTile: View {
    let title: String
    var detail: String? = nil
    let icon: String
    let hue: Hue
    var isWorking = false
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)
        Button(action: action) {
            HStack(spacing: 14) {
                FormMark(icon, hue: hue, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.brandHeading(18, relativeTo: .headline)).foregroundStyle(Theme.inkStrong)
                    if let detail { Text(detail).font(Theme.text(14)).foregroundStyle(Theme.inkSoft) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                if isWorking { ProgressView().controlSize(.small) } else { Glyph("chevron-right", size: 18).foregroundStyle(Theme.inkSoft) }
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: .infinity, alignment: .leading)
            .background(Theme.surface, in: shape)
            .overlay(shape.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
    }
}
