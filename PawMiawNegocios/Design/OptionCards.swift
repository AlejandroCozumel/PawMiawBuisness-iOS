//
//  OptionCards.swift
//  PawMiawNegocios
//
//  A choice of a TYPE/KIND/SERVICE (web `OptionCardGrid`, now `FormChoices`):
//  each option a `FormChoice` card on the form's grid — its hue mark, a
//  Fredoka title, a line under it, the tick once chosen, and why it can't be
//  chosen in its footer. `OptionCards` keeps its name for the sheets that use
//  it; `FormChoices` (FormKit.swift) is the same with checkboxes too.
//

import SwiftUI

struct OptionCard<Value: Hashable>: Identifiable {
    let value: Value
    let title: String
    var description: String? = nil
    var icon: String? = "circle"
    /// An older accent colour; the card's hue is the nearest one (`hue` wins when given).
    var accent: Color = Theme.lime
    /// Optional pill beside the title (e.g. "Recommended").
    var badge: String? = nil
    /// Shown but not choosable, with why.
    var unavailableReason: String? = nil
    /// The card's own hue (a kind of room, a sex).
    var ownHue: Hue? = nil
    /// Under a dashed rule: a price, whether it is free.
    var footer: String? = nil
    /// The mark's face instead of the icon: an emoji (a mood), or a photo URL (a location's picture).
    var emoji: String? = nil
    var photoURL: String? = nil

    var id: Value { value }
    var hue: Hue { ownHue ?? Hue.nearest(accent) }

    init(_ value: Value, title: String, description: String? = nil, icon: String? = "circle", accent: Color = Theme.lime, badge: String? = nil,
         unavailableReason: String? = nil, hue: Hue? = nil, footer: String? = nil, emoji: String? = nil, photoURL: String? = nil) {
        self.value = value
        self.title = title
        self.description = description
        self.icon = icon
        self.accent = accent
        self.badge = badge
        self.unavailableReason = unavailableReason
        self.ownHue = hue
        self.footer = footer
        self.emoji = emoji
        self.photoURL = photoURL
    }
}

struct OptionCards<Value: Hashable>: View {
    let options: [OptionCard<Value>]
    @Binding var selection: Value?
    /// The field is invalid: the cards take the coral edge.
    var invalid: Bool = false
    /// Picking moves the drawer on by itself (`FormChoices.confirms`).
    var confirms: Bool = false

    var body: some View {
        FormChoices(options: options, selection: $selection, invalid: invalid, confirms: confirms)
    }
}

extension OptionCards {
    /// A non-optional selection (a choice that always has a value).
    init(options: [OptionCard<Value>], selection: Binding<Value>, invalid: Bool = false, confirms: Bool = false) {
        self.options = options
        self._selection = Binding<Value?>(get: { selection.wrappedValue }, set: { if let value = $0 { selection.wrappedValue = value } })
        self.invalid = invalid
        self.confirms = confirms
    }
}
