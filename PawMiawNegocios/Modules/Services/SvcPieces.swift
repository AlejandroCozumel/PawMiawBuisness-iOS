//
//  SvcPieces.swift
//  PawMiawNegocios
//
//  The few web pieces only the Services pages draw (the tab bar, chips, the
//  settings card, the save bar and the context pills are the kit's): the care
//  card's handling tags, the report's choice chip, the "Asked for" box, the
//  "couldn't load" line and the message preview.
//

import SwiftUI

// MARK: - Chips

/// The care card's handling tags (web `HandlingChips`): what can hurt someone or
/// lose the pet first, in red with the shield; a nervous pet in mango; the rest pink.
struct SvcHandlingChips: View {
    let tags: [String]
    /// The home visit's card shows them a size up.
    var large: Bool = false

    var body: some View {
        if !tags.isEmpty {
            FlowLayout(spacing: 4) {
                ForEach(tags.sorted { SvcHandling.warn.contains($0) && !SvcHandling.warn.contains($1) }, id: \.self) { tag in
                    let warn = SvcHandling.warn.contains(tag)
                    HStack(spacing: 4) {
                        if warn { Glyph("shield-alert", size: 12) }
                        Text(SvcReportText.option(tag)).lineLimit(1)
                    }
                    .font(.brandText(large ? 12.5 : 10.9, weight: .heavy))
                    .foregroundStyle(warn ? Theme.destructive : Theme.inkStrong)
                    .padding(.horizontal, large ? 10 : 8)
                    .padding(.vertical, large ? 4 : 2)
                    .background(warn ? AnyShapeStyle(Theme.wash(Theme.destructive, 12)) : tag == "nervous" ? AnyShapeStyle(Theme.wash(Theme.mango, 32)) : AnyShapeStyle(Theme.wash(Theme.pink, 22)), in: Capsule())
                }
            }
        }
    }
}

/// One choice of a report or a care card (web: the `min-h-8` option buttons):
/// 32 tall, a 2 pt border; chosen = solid PAW Blue, or red for a worry ("Diarrhea", "Bites").
struct SvcChoiceChip: View {
    let title: String
    let isSelected: Bool
    var danger: Bool = false
    let action: () -> Void

    private var ink: Color {
        guard isSelected else { return Theme.inkSoft }
        return danger ? Theme.destructive : Theme.onBlue
    }

    private var fill: AnyShapeStyle {
        guard isSelected, !danger else { return AnyShapeStyle(Color.clear) }
        return AnyShapeStyle(Theme.blue)
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.brandText(14, weight: .bold))
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minHeight: 32)
                .foregroundStyle(ink)
                .background(fill, in: Capsule())
                .overlay(Capsule().strokeBorder(isSelected ? (danger ? Theme.destructive : Theme.blue) : Theme.borderSoft, lineWidth: Theme.borderWidth))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// What the owner asked the groomer for, in their words (web: the aqua "Asked for" box).
struct SvcAskedBox: View {
    let text: String
    var lineLimit: Int? = 3

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Eyebrow(L("Asked for"), size: 9.9)
            Text(text).font(Theme.text(14)).foregroundStyle(Theme.inkStrong).lineLimit(lineLimit)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash(Theme.aqua, 14), in: RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
    }
}

// MARK: - Settings

/// The message as it lands in the chat: a bubble in WhatsApp's green (web: the settings' preview).
struct SvcMessagePreview: View {
    let text: String
    let standard: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(standard ? L("Preview · standard message") : L("Preview"), size: 10.6)
            Text(text)
                .font(Theme.text(14))
                .foregroundStyle(Theme.inkStrong)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(Theme.wash(ProviderState.done.color, 18), in: UnevenRoundedRectangle(topLeadingRadius: 17.6, bottomLeadingRadius: 4.8, bottomTrailingRadius: 17.6, topTrailingRadius: 17.6, style: .continuous))
        }
    }
}

/// The "Add:" row of a message's placeholders ({pet}, {client}…), each a small mono pill.
struct SvcPlaceholderRow: View {
    let placeholders: [String]
    let onAdd: (String) -> Void
    var trailing: String? = nil
    var extra: (title: String, action: () -> Void)? = nil

    var body: some View {
        FlowLayout(spacing: 6) {
            Text(L("Add:")).font(Theme.text(12)).foregroundStyle(Theme.inkSoft)
            ForEach(placeholders, id: \.self) { token in
                Button { onAdd(token) } label: {
                    Text(token)
                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                        .foregroundStyle(Theme.inkStrong)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
                }
                .buttonStyle(.plain)
            }
            if let extra {
                Button(action: extra.action) {
                    Text(extra.title).font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.blue).padding(.horizontal, 10).frame(minHeight: 28)
                }
                .buttonStyle(.plain)
            }
            if let trailing { Text(trailing).font(Theme.text(12)).foregroundStyle(Theme.inkSoft) }
        }
    }
}
