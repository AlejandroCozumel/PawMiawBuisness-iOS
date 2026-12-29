//
//  HomeOfferCard.swift
//  PawMiawNegocios
//
//  The one small card a Free business sees on Home, and only when the server says so
//  (`offer.card`, PlanOffer): bring the team in, once the business is being used, or the
//  files are almost full. Closed, it stays away for a month on every device.
//

import SwiftUI

struct HomeOfferCard: View {
    let offer: PlanOffer
    let onClose: () -> Void
    @State private var width: CGFloat = 0

    private var storage: Bool { offer.card == "storage" }
    private var hue: Color { storage ? Theme.mango : Hue.sky.color }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
        HStack(alignment: .bottom, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(storage ? L("Your files are almost full") : L("Bring your team in")).font(.brandHeading(20, relativeTo: .title3)).foregroundStyle(Theme.inkStrong)
                    .padding(.trailing, storage ? 32 : 0)
                Text(detail).font(Theme.text(15)).foregroundStyle(Theme.inkMuted)
                if storage, let used = offer.storage?.usedBytes, let limit = offer.storage?.limitBytes {
                    ProgressBar(value: used / max(1, limit), height: 10, track: Theme.surface, fill: Theme.mango).padding(.vertical, 8)
                }
                PMButton(storage ? L("See my files") : offer.trial.eligible ? L("Try it") : L("See the plans"), size: .compact, action: open)
                    .fixedSize().padding(.top, 8)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 16)
            if !storage {
                Image(PlanArt.crew.rawValue).resizable().scaledToFit()
                    .frame(width: min(260, width * 0.44))
                    .accessibilityHidden(true)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, storage ? 16 : 10)
        .frame(maxWidth: .infinity)
        .background(Theme.wash(hue, storage ? 24 : 32), in: shape)
        .overlay(alignment: .topTrailing) {
            Button(action: close) {
                Glyph("x", size: 18).foregroundStyle(Theme.inkMuted).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L("Close"))
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    private var detail: String {
        if storage { return LF("%1$@ of %2$@", PlanLimitRefusal.bytes(offer.storage?.usedBytes ?? 0), PlanLimitRefusal.bytes(offer.storage?.limitBytes ?? 0)) }
        return offer.trial.eligible ? LF("%d days free. No card.", offer.trial.days) : LF("From %@ a month", PlanCatalog.usd(PlanCatalog.plans[0].monthly))
    }

    private func open() {
        PlanLimit.show(PlanLimitRefusal(code: storage ? "storage_limit_reached" : "seat_limit_reached", limit: storage ? offer.storage?.limitBytes : 1, current: offer.storage?.usedBytes))
    }

    private func close() {
        guard let card = offer.card else { return }
        onClose()
        Task { try? await PlanOffer.dismiss(card) }
    }
}
