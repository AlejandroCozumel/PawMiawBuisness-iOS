//
//  PhotoField.swift
//  PawMiawNegocios
//
//  One field for every photo a form takes (a pet, a person, a logo, a place,
//  a report), drawn as the form kit's `FormPhoto` (FormPhoto.swift): the
//  avatar with its camera badge (round for faces, rounded square otherwise),
//  the words to add or change it beside it, × to take a new pick back out,
//  and "Removed when you save. Undo" when the saved one may go.
//

import SwiftUI

struct PhotoField: View {
    enum Shape { case circle, rounded }

    let label: String
    var hint: String? = nil
    /// The saved photo's URL, if any.
    var currentURL: String? = nil
    @Binding var draft: PhotoDraft
    var shape: Shape = .rounded
    var optional: Bool = true
    /// Whether the saved photo can be removed from here.
    var allowsRemove: Bool = true
    var addTitle: String = L("Add a photo")
    var changeTitle: String = L("Change photo")
    var removeTitle: String = L("Remove")
    /// The button that removes the SAVED photo, when it should read differently
    /// from removing a new pick ("Use the business’s logo").
    var removeSavedTitle: String? = nil
    var removedNote: String = L("Removed when you save.")
    var key: String? = nil
    var form: FormState? = nil
    /// What shows until there is a photo (a person's initials, a pet's species).
    var placeholder: FormPhoto.Placeholder = .image
    /// How much of the photo is kept: a circle for a face, all of it unless told.
    var cut: PhotoCut? = nil

    @State private var open = 0

    private var hasImage: Bool { draft.preview != nil || (currentURL?.nonEmpty != nil && !draft.removed) }

    var body: some View {
        FormField(label: label, key: key, hint: hint, form: form, optional: optional) {
            HStack(alignment: .center, spacing: 16) {
                FormPhoto(label: label, currentURL: currentURL, draft: $draft, placeholder: placeholder,
                          shape: shape == .circle ? .circle : .rounded, size: shape == .circle ? 72 : 88,
                          allowsRemove: allowsRemove, removeSavedTitle: removeSavedTitle,
                          removedNote: removedNote, openRequest: open, cut: cut)
                    .padding(.top, 6)
                Button { open += 1 } label: {
                    Text(hasImage ? changeTitle : addTitle).font(Theme.text(14, weight: .bold)).foregroundStyle(Theme.blueText)
                }
                .buttonStyle(.plain)
                Spacer(minLength: 0)
            }
        }
    }
}
