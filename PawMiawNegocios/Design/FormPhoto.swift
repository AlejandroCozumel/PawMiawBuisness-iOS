//
//  FormPhoto.swift
//  PawMiawNegocios
//
//  Photos in a form (web form-photo.tsx, form-kit.css "Photos").
//
//  - `FormPhoto`: one photo (a client's, a pet's) as their avatar — 72 pt,
//    round, the camera badge on its edge, initials or a paw until there is
//    one. A tap chooses one (the library, or the camera where there is one);
//    it shows at once, and × takes a new one back out before saving. Put it in
//    its block's title (`FormBlock(action:)`). Two things the web is getting
//    too: a photo is shrunk to fit (ImageUpload), never refused for its size;
//    and the SAVED photo can be removed ("Removed when you save. Undo") from
//    the × on it, its long-press menu, or the menu a tap opens.
//  - `FormPhotos`: several (references, a report's, evidence): thumbnails that
//    open full screen, × on each, a spinner while one uploads, then the tile
//    that adds more ("2 of 6"), several at once up to the limit.
//  - `Initials(name)`: a form photo's placeholder.
//

import SwiftUI
import PhotosUI
import UIKit

/// A form's photo placeholder: the person's first two initials (web `Initials`).
struct Initials: View {
    let name: String
    init(_ name: String) { self.name = name }

    static func letters(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        Text(Self.letters(name)).font(.brandHeading(20, relativeTo: .title3))
    }
}

/// The camera, where the device has one (UIImagePickerController).
struct CameraPicker: UIViewControllerRepresentable {
    let onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    static var available: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// One photo as an avatar (web `FormPhoto`). `draft` is the new photo (or the saved one removed);
/// the form uploads it when it saves.
struct FormPhoto: View {
    enum Placeholder {
        /// The person's initials.
        case initials(String)
        /// A pet's species face (a paw when unknown).
        case species(String?)
        /// The add-a-photo picture.
        case image
    }
    enum Shape { case circle, rounded }

    /// What the photo is, for VoiceOver: "Client photo".
    let label: String
    /// The photo already saved, shown until another is chosen or it is removed.
    var currentURL: String? = nil
    @Binding var draft: PhotoDraft
    var placeholder: Placeholder = .image
    var shape: Shape = .circle
    var size: CGFloat = 72
    var hue: Hue? = nil
    /// The saved photo can be removed from here.
    var allowsRemove: Bool = true
    /// The words that remove the SAVED photo ("Use the business’s logo").
    var removeSavedTitle: String? = nil
    var removedNote: String = L("Removed when you save.")
    var disabled: Bool = false
    var key: String? = nil
    var form: FormState? = nil
    /// Counts taps on something beside the photo that opens the same choice ("Change photo").
    var openRequest: Int = 0

    @State private var item: PhotosPickerItem?
    @State private var choosing = false
    @State private var library = false
    @State private var camera = false
    @State private var loading = false
    @Environment(\.formHue) private var blockHue

    init(label: String, currentURL: String? = nil, draft: Binding<PhotoDraft>, placeholder: Placeholder = .image, shape: Shape = .circle,
         size: CGFloat = 72, hue: Hue? = nil, allowsRemove: Bool = true, removeSavedTitle: String? = nil,
         removedNote: String = L("Removed when you save."), disabled: Bool = false, key: String? = nil, form: FormState? = nil, openRequest: Int = 0) {
        self.label = label
        self.currentURL = currentURL
        self._draft = draft
        self.placeholder = placeholder
        self.shape = shape
        self.size = size
        self.hue = hue
        self.allowsRemove = allowsRemove
        self.removeSavedTitle = removeSavedTitle
        self.removedNote = removedNote
        self.disabled = disabled
        self.key = key
        self.form = form
        self.openRequest = openRequest
    }

    private var shownHue: Hue { hue ?? blockHue ?? .sky }
    private var saved: URL? { draft.removed ? nil : APIConfig.assetURL(currentURL) }
    private var hasImage: Bool { draft.preview != nil || saved != nil }
    /// The saved photo is on and may go.
    private var savedRemovable: Bool { allowsRemove && draft.preview == nil && saved != nil }
    private var outline: AnyShape { shape == .circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous)) }
    private var error: String? { key.flatMap { form?.error($0) } }

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                Button(action: tap) { face }
                    .buttonStyle(.plain)
                    .disabled(disabled || loading)
                    .accessibilityLabel("\(label): \(hasImage ? L("change photo") : L("add a photo"))")
                    .contextMenu { if !disabled { menuItems } }
                if !disabled, draft.preview != nil || savedRemovable {
                    Button(action: removeShown) {
                        Glyph("x", size: 12)
                            .foregroundStyle(Theme.surface)
                            .frame(width: 24, height: 24)
                            .background(Theme.inkStrong, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 12, y: -12)
                    .accessibilityLabel(draft.preview != nil ? L("Remove the new photo") : (removeSavedTitle ?? L("Remove photo")))
                }
            }
            if draft.removed {
                HStack(spacing: 4) {
                    Text(removedNote).foregroundStyle(Theme.inkSoft)
                    Button(L("Undo")) { draft.removed = false }.foregroundStyle(Theme.blueText).fontWeight(.bold)
                }
                .font(Theme.text(12))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 160)
            }
            if let error {
                Text(error).font(Theme.text(12, weight: .medium)).foregroundStyle(Theme.coral).multilineTextAlignment(.center).frame(maxWidth: 160)
            }
        }
        .id(key ?? label)
        .confirmationDialog(label, isPresented: $choosing, titleVisibility: .hidden) { menuItems }
        .photosPicker(isPresented: $library, selection: $item, matching: .images)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in take(ImageUpload.jpeg(image)) }.ignoresSafeArea()
        }
        .onChange(of: openRequest) { _, _ in if !disabled { tap() } }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            loading = true
            Task {
                defer { loading = false; item = nil }
                take(await ImageUpload.load(picked))
            }
        }
    }

    private var face: some View {
        ZStack {
            if let preview = draft.preview {
                Image(uiImage: preview).resizable().scaledToFill()
            } else if let saved {
                AsyncImage(url: saved) { phase in
                    if let image = phase.image { image.resizable().scaledToFill() } else { ProgressView() }
                }
            } else {
                placeholderView.foregroundStyle(shownHue.ink)
            }
            if loading { ProgressView().tint(Theme.blue) }
        }
        .frame(width: size, height: size)
        .background(Theme.wash(shownHue.color, 24))
        .clipShape(outline)
        .overlay {
            if hasImage {
                outline.stroke(Theme.surface, lineWidth: Theme.borderWidth)
            } else {
                outline.stroke(Theme.mix(shownHue.color, 70, with: Theme.borderSoft), style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4]))
            }
        }
        .background {
            if hasImage { outline.stroke(Theme.mix(shownHue.color, 55, with: Theme.borderSoft), lineWidth: Theme.borderWidth * 2) }
        }
        .overlay(alignment: .bottomTrailing) {
            if !disabled {
                Glyph("camera", size: 14)
                    .foregroundStyle(Theme.onBlue)
                    .frame(width: 28, height: 28)
                    .background(Theme.blue, in: Circle())
                    .overlay(Circle().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
                    .offset(x: 2, y: 2)
            }
        }
        .contentShape(outline)
    }

    @ViewBuilder
    private var placeholderView: some View {
        switch placeholder {
        case .initials(let name) where !Initials.letters(name).isEmpty: Initials(name)
        case .species(let species): Glyph(PetAvatar.glyph(for: species), size: 26)
        default: Glyph("image-plus", size: 24)
        }
    }

    @ViewBuilder
    private var menuItems: some View {
        Button { library = true } label: { GlyphLabel(L("Choose from library"), icon: "images") }
        if CameraPicker.available {
            Button { camera = true } label: { GlyphLabel(L("Take a photo"), icon: "camera") }
        }
        if draft.preview != nil {
            Button(role: .destructive) { clearNew() } label: { GlyphLabel(L("Remove the new photo"), icon: "x") }
        } else if savedRemovable {
            Button(role: .destructive) { draft.removed = true } label: { GlyphLabel(removeSavedTitle ?? L("Remove photo"), icon: "trash-2") }
        }
    }

    /// The camera or anything to remove: ask; else straight to the library.
    private func tap() {
        if CameraPicker.available || draft.preview != nil || savedRemovable { choosing = true } else { library = true }
    }

    private func removeShown() {
        if draft.preview != nil { clearNew() } else { draft.removed = true }
    }

    private func clearNew() {
        draft.data = nil
        draft.preview = nil
    }

    private func take(_ data: Data?) {
        guard let data else {
            Toast.error(L("That photo could not be read. Try another one."))
            return
        }
        draft.data = data
        draft.preview = UIImage(data: data)
        draft.removed = false
        if let key { form?.clear(key) }
    }
}

/// One of `FormPhotos`' photos.
struct FormPhotoItem: Identifiable {
    let id: String
    var image: UIImage? = nil
    var url: String? = nil
    /// Still uploading: shown, not yet removable.
    var busy: Bool = false
    /// Faded (a saved one to be removed on save).
    var dimmed: Bool = false
    /// Under the thumbnail: a file's name, "Removed on save".
    var caption: String? = nil
    /// Its place in the upload order, on its corner.
    var place: Int? = nil
    /// The corner control (× unless told: ↶ to keep a removed one).
    var removeIcon: String = "x"
    var removeLabel: String? = nil

    init(id: String, image: UIImage? = nil, url: String? = nil, busy: Bool = false, dimmed: Bool = false, caption: String? = nil,
         place: Int? = nil, removeIcon: String = "x", removeLabel: String? = nil) {
        self.id = id
        self.image = image
        self.url = url
        self.busy = busy
        self.dimmed = dimmed
        self.caption = caption
        self.place = place
        self.removeIcon = removeIcon
        self.removeLabel = removeLabel
    }
}

/// Several photos (web `FormPhotos`): 88 pt thumbnails that open full screen with a tap, × on each
/// (a spinner instead while one uploads), then the tile that adds more — "Add a photo", "2 of 6",
/// several at once up to `max`, the camera too. Photos come shrunk and as JPEG (`onAdd`), or as the
/// picker's items (`onPick`) where the form reads them itself. `face` draws a thumbnail that isn't
/// a picture (a PDF); `onMove` lets a long-press drag change the order.
struct FormPhotos<Face: View, Extra: View>: View {
    let label: String
    let items: [FormPhotoItem]
    let max: Int
    var adding: Bool = false
    var disabled: Bool = false
    var hue: Hue? = nil
    /// Shrunk JPEGs, at most the room left.
    var onAdd: (([Data]) -> Void)? = nil
    /// The picker's items as they are (a form that keeps the original file).
    var onPick: (([PhotosPickerItem]) -> Void)? = nil
    let onRemove: (String) -> Void
    /// Moves the first item to the place of the second.
    var onMove: ((String, String) -> Void)? = nil
    /// Opens an item itself (a file) instead of the full-screen photo.
    var onOpen: ((String) -> Void)? = nil
    @ViewBuilder var face: (FormPhotoItem) -> Face
    /// More ways to add, after the add tile ("Choose files").
    @ViewBuilder var extra: () -> Extra

    @State private var picked: [PhotosPickerItem] = []
    @State private var library = false
    @State private var camera = false
    @State private var choosing = false
    @State private var loading = false
    @State private var opened: FormPhotoItem?
    @State private var dragging: String?
    @Environment(\.formHue) private var blockHue

    init(label: String, items: [FormPhotoItem], max: Int, adding: Bool = false, disabled: Bool = false, hue: Hue? = nil,
         onAdd: (([Data]) -> Void)? = nil, onPick: (([PhotosPickerItem]) -> Void)? = nil, onRemove: @escaping (String) -> Void,
         onMove: ((String, String) -> Void)? = nil, onOpen: ((String) -> Void)? = nil,
         @ViewBuilder face: @escaping (FormPhotoItem) -> Face, @ViewBuilder extra: @escaping () -> Extra) {
        self.label = label
        self.items = items
        self.max = max
        self.adding = adding
        self.disabled = disabled
        self.hue = hue
        self.onAdd = onAdd
        self.onPick = onPick
        self.onRemove = onRemove
        self.onMove = onMove
        self.onOpen = onOpen
        self.face = face
        self.extra = extra
    }

    private var shownHue: Hue { hue ?? blockHue ?? .sky }
    private var left: Int { Swift.max(0, max - items.count) }
    private var tile: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    var body: some View {
        FlowLayout(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                thumbnail(item, index: index)
            }
            if !disabled && left > 0 { addTile }
            extra()
        }
        .animation(.easeInOut(duration: 0.2), value: items.map(\.id))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .confirmationDialog(L("Add a photo"), isPresented: $choosing, titleVisibility: .hidden) {
            Button { library = true } label: { GlyphLabel(L("Choose from library"), icon: "images") }
            Button { camera = true } label: { GlyphLabel(L("Take a photo"), icon: "camera") }
        }
        .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: Swift.max(1, left), matching: .images)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                if let data = ImageUpload.jpeg(image) { onAdd?([data]) }
            }
            .ignoresSafeArea()
        }
        .fullScreenCover(item: $opened) { item in FormPhotoViewer(item: item) }
        .onChange(of: picked) { _, chosen in
            guard !chosen.isEmpty else { return }
            let usable = Array(chosen.prefix(left))
            picked = []
            if let onPick {
                onPick(usable)
                return
            }
            loading = true
            Task {
                defer { loading = false }
                var datas: [Data] = []
                for item in usable { if let data = await ImageUpload.load(item) { datas.append(data) } }
                if datas.count < usable.count { Toast.error(L("That photo could not be read. Try another one.")) }
                if !datas.isEmpty { onAdd?(datas) }
            }
        }
    }

    private func thumbnail(_ item: FormPhotoItem, index: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                if let onOpen { onOpen(item.id) } else if item.image != nil || item.url != nil { opened = item }
            } label: {
                ZStack {
                    Theme.surfaceMuted
                    face(item)
                }
                .frame(width: 88, height: 88)
                .clipShape(tile)
                .overlay(tile.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
                .opacity(item.dimmed ? 0.4 : 1)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(item.caption ?? "\(label) \(index + 1)")
            .overlay {
                if item.busy {
                    ProgressView().tint(Theme.blue)
                        .frame(width: 88, height: 88)
                        .background(Theme.surface.opacity(0.55), in: tile)
                }
            }
            .overlay(alignment: .bottomLeading) {
                if let place = item.place {
                    Text("\(place)")
                        .font(.brandText(11, weight: .heavy))
                        .foregroundStyle(Theme.surface)
                        .frame(width: 22, height: 22)
                        .background(Theme.inkStrong, in: Circle())
                        .padding(5)
                        .accessibilityHidden(true)
                }
            }
            .overlay(alignment: .topTrailing) {
                if !item.busy && !disabled {
                    Button { onRemove(item.id) } label: {
                        Glyph(item.removeIcon, size: 12)
                            .foregroundStyle(Theme.surface)
                            .frame(width: 24, height: 24)
                            .background(Theme.inkStrong, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
                            .frame(width: 40, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .offset(x: 12, y: -12)
                    .accessibilityLabel(item.removeLabel ?? LF("Remove photo %d", index + 1))
                }
            }
            if let caption = item.caption {
                Text(caption).font(Theme.text(11, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1).truncationMode(.middle)
                    .frame(width: 88, alignment: .leading)
            }
        }
        .modifier(PhotoReorder(id: item.id, enabled: onMove != nil && !disabled, dragging: $dragging, onMove: onMove))
    }

    private var addTile: some View {
        Button {
            if CameraPicker.available { choosing = true } else { library = true }
        } label: {
            VStack(spacing: 2) {
                if adding || loading {
                    ProgressView().tint(shownHue.ink)
                } else {
                    Glyph("image-plus", size: 20).foregroundStyle(shownHue.ink)
                }
                Text(L("Add a photo")).font(Theme.text(12, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Text(LF("%d of %d", items.count, max)).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft).monospacedDigit()
            }
            .multilineTextAlignment(.center)
            .frame(width: 88, height: 88)
            .background(Theme.wash(shownHue.color, 10), in: tile)
            .overlay(tile.strokeBorder(Theme.mix(shownHue.color, 70, with: Theme.borderSoft), style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4])))
            .contentShape(tile)
        }
        .buttonStyle(.plain)
        .disabled(adding || loading)
    }
}

extension FormPhotos where Face == FormPhotoFace, Extra == EmptyView {
    /// Pictures only: each thumbnail its image or URL.
    init(label: String, items: [FormPhotoItem], max: Int, adding: Bool = false, disabled: Bool = false, hue: Hue? = nil,
         onAdd: @escaping ([Data]) -> Void, onRemove: @escaping (String) -> Void) {
        self.init(label: label, items: items, max: max, adding: adding, disabled: disabled, hue: hue, onAdd: onAdd, onRemove: onRemove,
                  face: { FormPhotoFace(item: $0) }, extra: { EmptyView() })
    }
}

/// A thumbnail's picture: its image, else its URL.
struct FormPhotoFace: View {
    let item: FormPhotoItem
    var body: some View {
        if let image = item.image {
            Image(uiImage: image).resizable().scaledToFill()
        } else if let url = APIConfig.assetURL(item.url) {
            AsyncImage(url: url) { phase in
                if let image = phase.image { image.resizable().scaledToFill() } else { ProgressView() }
            }
        }
    }
}

/// A photo whole, on black, with Close.
private struct FormPhotoViewer: View {
    let item: FormPhotoItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Color.black.ignoresSafeArea()
            Group {
                if let image = item.image {
                    Image(uiImage: image).resizable().scaledToFit()
                } else if let url = APIConfig.assetURL(item.url) {
                    AsyncImage(url: url) { phase in
                        if let image = phase.image { image.resizable().scaledToFit() } else { ProgressView().tint(.white) }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            IconCircleButton(systemImage: "x", label: L("Close"), tint: .white, size: 44, bordered: false) { dismiss() }
                .padding(16)
        }
    }
}

/// A long-press drag onto another thumbnail moves it there.
private struct PhotoReorder: ViewModifier {
    let id: String
    let enabled: Bool
    @Binding var dragging: String?
    let onMove: ((String, String) -> Void)?

    func body(content: Content) -> some View {
        if enabled, let onMove {
            content
                .onDrag {
                    dragging = id
                    return NSItemProvider(object: id as NSString)
                }
                .onDrop(of: [.text], delegate: Drop(target: id, dragging: $dragging, onMove: onMove))
        } else {
            content
        }
    }

    private struct Drop: DropDelegate {
        let target: String
        @Binding var dragging: String?
        let onMove: (String, String) -> Void

        func dropEntered(info: DropInfo) {
            guard let dragging, dragging != target else { return }
            onMove(dragging, target)
        }
        func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: .move) }
        func performDrop(info: DropInfo) -> Bool {
            dragging = nil
            return true
        }
    }
}
