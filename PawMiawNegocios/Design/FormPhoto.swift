//
//  FormPhoto.swift
//  PawMiawNegocios
//
//  Photos in a form (web form-photo.tsx, form-kit.css "Photos").
//
//  - `FormPhoto`: one photo (a client's, a pet's) as their avatar — 72 pt,
//    round, the camera badge on its edge, initials or a paw until there is
//    one. A tap opens the photo's drawer (PhotoDrawer.swift): take or choose
//    one, place it, turn it, delete it. × takes it off at once; a SAVED one
//    says "Removed when you save. Undo". Put it in its block's title.
//  - `FormPhotos`: several (references, an incident's, a record's files): big
//    squares across the whole width. A tap opens them whole (PhotoViewer.swift);
//    hold one and drag it to change the order; × takes one out; the last
//    square adds more, several at once up to the limit.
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

    /// How much of the photo is kept; a circle for a round one, all of it otherwise.
    var cut: PhotoCut? = nil

    @State private var open = false
    @Environment(\.formHue) private var blockHue

    init(label: String, currentURL: String? = nil, draft: Binding<PhotoDraft>, placeholder: Placeholder = .image, shape: Shape = .circle,
         size: CGFloat = 72, hue: Hue? = nil, allowsRemove: Bool = true, removeSavedTitle: String? = nil,
         removedNote: String = L("Removed when you save."), disabled: Bool = false, key: String? = nil, form: FormState? = nil, openRequest: Int = 0, cut: PhotoCut? = nil) {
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
        self.cut = cut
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
                    .disabled(disabled)
                    .accessibilityLabel("\(label): \(hasImage ? L("see or change the photo") : L("add a photo"))")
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
                FieldError(error).multilineTextAlignment(.center).frame(maxWidth: 160)
            }
        }
        .id(key ?? label)
        .sheet(isPresented: $open) {
            PhotoDrawer(title: label, currentURL: currentURL, draft: $draft, cut: cut ?? (shape == .circle ? .circle : .whole),
                        allowsRemove: allowsRemove, removeSavedTitle: removeSavedTitle)
        }
        .onChange(of: openRequest) { _, _ in if !disabled { tap() } }
        .onChange(of: draft.data) { _, data in if data != nil, let key { form?.clear(key) } }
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

    private func tap() { open = true }

    private func removeShown() {
        if draft.preview != nil { draft = PhotoDraft() } else { draft.removed = true }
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
    /// It can change places with the others.
    var movable: Bool = true
    /// Reads the picture where an address alone is not enough (a record's file).
    var load: (() async -> UIImage?)? = nil
    /// The corner control (× unless told: ↶ to keep a removed one).
    var removeIcon: String = "x"
    var removeLabel: String? = nil

    init(id: String, image: UIImage? = nil, url: String? = nil, busy: Bool = false, dimmed: Bool = false, caption: String? = nil,
         movable: Bool = true, load: (() async -> UIImage?)? = nil, removeIcon: String = "x", removeLabel: String? = nil) {
        self.id = id
        self.image = image
        self.url = url
        self.busy = busy
        self.dimmed = dimmed
        self.caption = caption
        self.movable = movable
        self.load = load
        self.removeIcon = removeIcon
        self.removeLabel = removeLabel
    }
}

/// Several photos (web `FormPhotos`): squares across the whole width, then the one that adds more
/// ("Add a photo", "2 of 6"). A tap opens them whole; `onMove` lets one be held and dragged to another
/// place, with its number on its corner; × takes one out (a spinner instead while it uploads). Photos
/// come shrunk and as JPEG (`onAdd`), or as the picker's items (`onPick`) where the form keeps the file.
/// `face` draws one that isn't a picture (a PDF).
struct FormPhotos<Face: View, Extra: View>: View {
    let label: String
    let items: [FormPhotoItem]
    let max: Int
    var adding: Bool = false
    var disabled: Bool = false
    var hue: Hue? = nil
    /// Shrunk JPEGs, at most the room left (the camera's always come here).
    let onAdd: ([Data]) -> Void
    /// The picker's items as they are (a form that keeps the original file).
    var onPick: (([PhotosPickerItem]) -> Void)? = nil
    let onRemove: (String) -> Void
    /// Moves the first item to the place of the second.
    var onMove: ((String, String) -> Void)? = nil
    @ViewBuilder var face: (FormPhotoItem) -> Face
    /// More ways to add, under the photos ("Choose files").
    @ViewBuilder var extra: () -> Extra

    @State private var picked: [PhotosPickerItem] = []
    @State private var library = false
    @State private var choosing = false
    @State private var loading = false
    @State private var opened: Opened?
    @State private var width: CGFloat = 0
    /// The one held, where the finger is and where it was taken from.
    @State private var held: String?
    /// The order while one is held: two quick moves can come before the form's own order is drawn again.
    @State private var order: [String] = []
    @State private var finger: CGPoint = .zero
    @State private var grab: CGSize = .zero
    @State private var moves = 0
    @Environment(\.formHue) private var blockHue
    @Namespace private var space

    private struct Opened: Identifiable { let id: String }

    init(label: String, items: [FormPhotoItem], max: Int, adding: Bool = false, disabled: Bool = false, hue: Hue? = nil,
         onAdd: @escaping ([Data]) -> Void, onPick: (([PhotosPickerItem]) -> Void)? = nil, onRemove: @escaping (String) -> Void,
         onMove: ((String, String) -> Void)? = nil,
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
        self.face = face
        self.extra = extra
    }

    private var shownHue: Hue { hue ?? blockHue ?? .sky }
    private var left: Int { Swift.max(0, max - items.count) }
    private var tile: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }
    private var reorders: Bool { onMove != nil && !disabled && items.count(where: \.movable) > 1 }

    // MARK: The squares

    private static var gap: CGFloat { 12 }
    /// Three across a phone, more where there is room.
    private var columns: Int { Swift.max(3, Int((width + Self.gap) / (116 + Self.gap))) }
    private var side: CGFloat { Swift.max(0, (width - Self.gap * CGFloat(columns - 1)) / CGFloat(columns)) }
    private var count: Int { items.count + (!disabled && left > 0 ? 1 : 0) }
    private var height: CGFloat {
        let rows = CGFloat((count + columns - 1) / columns)
        return rows == 0 ? 0 : rows * side + (rows - 1) * Self.gap
    }
    private func origin(_ index: Int) -> CGSize {
        CGSize(width: CGFloat(index % columns) * (side + Self.gap), height: CGFloat(index / columns) * (side + Self.gap))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ZStack(alignment: .topLeading) {
                Color.clear.frame(maxWidth: .infinity).frame(height: 0)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
                if side > 0 {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        square(item, index: index)
                            .offset(held == item.id ? CGSize(width: finger.x - grab.width, height: finger.y - grab.height) : origin(index))
                            .zIndex(held == item.id ? 1 : 0)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                    if !disabled && left > 0 { addTile.offset(origin(items.count)) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: height, alignment: .top)
            .coordinateSpace(.named("photos"))
            .animation(.spring(response: 0.32, dampingFraction: 0.82), value: items.map(\.id))
            .animation(.spring(response: 0.28, dampingFraction: 0.75), value: held)
            .sensoryFeedback(.selection, trigger: moves)
            if reorders {
                Text(L("Hold a photo and drag it to change the order.")).font(Theme.text(13)).foregroundStyle(Theme.inkSoft)
                    .fixedSize(horizontal: false, vertical: true)
            }
            extra()
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .sheet(isPresented: $choosing) {
            AddPhotosDrawer(left: left, onImage: { image in
                if let data = ImageUpload.jpeg(image) { onAdd([data]) }
            }, onPicked: { picked = $0 })
        }
        .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: Swift.max(1, left), selectionBehavior: .ordered, matching: .images)
        .fullScreenCover(item: $opened) { start in
            PhotoViewer(photos: pictures, start: start.id, onRemove: disabled ? nil : onRemove,
                        onFirst: reorders ? { id in if let first = items.first(where: \.movable), first.id != id { putFirst(id) } } : nil)
                .navigationTransition(.zoom(sourceID: start.id, in: space))
        }
        .onChange(of: picked) { _, chosen in add(chosen) }
    }

    private var pictures: [ViewedPhoto] {
        items.filter { $0.image != nil || $0.url != nil || $0.load != nil }.map {
            ViewedPhoto(id: $0.id, image: $0.image, url: $0.url, load: $0.load, caption: $0.caption,
                        removable: !$0.busy && !$0.dimmed, movable: $0.movable)
        }
    }

    /// One place at a time, so every form's `onMove` stays "this one takes that one's place".
    private func putFirst(_ id: String) {
        guard let onMove, let first = items.first(where: \.movable) else { return }
        onMove(id, first.id)
    }

    private func add(_ chosen: [PhotosPickerItem]) {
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
            if !datas.isEmpty { onAdd(datas) }
        }
    }

    // MARK: Holding one

    private func hold(_ item: FormPhotoItem, _ phase: HoldAndDrag.Phase, at point: CGPoint) {
        switch phase {
        case .began:
            guard let index = items.firstIndex(where: { $0.id == item.id }) else { return }
            let from = origin(index)
            grab = CGSize(width: point.x - from.width, height: point.y - from.height)
            finger = point
            order = items.map(\.id)
            held = item.id
            moves += 1
        case .moved:
            guard held == item.id else { return }
            finger = point
            let centre = CGPoint(x: point.x - grab.width + side / 2, y: point.y - grab.height + side / 2)
            let column = Swift.min(columns - 1, Swift.max(0, Int(centre.x / (side + Self.gap))))
            let row = Swift.max(0, Int(centre.y / (side + Self.gap)))
            let target = Swift.min(order.count - 1, row * columns + column)
            guard order.indices.contains(target), let from = order.firstIndex(of: item.id), from != target,
                  items.first(where: { $0.id == order[target] })?.movable == true else { return }
            let taken = order[target]
            order.insert(order.remove(at: from), at: target)
            onMove?(item.id, taken)
            moves += 1
        case .ended:
            held = nil
        }
    }

    private func square(_ item: FormPhotoItem, index: Int) -> some View {
        let opens = item.image != nil || item.url != nil || item.load != nil
        return ZStack {
            Theme.surfaceMuted
            face(item)
        }
        .frame(width: side, height: side)
        .overlay(alignment: .bottom) {
            if let caption = item.caption {
                Text(caption).font(Theme.text(11, weight: .bold)).foregroundStyle(Theme.inkStrong).lineLimit(1).truncationMode(.middle)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .frame(maxWidth: .infinity)
                    .background(Theme.surface.opacity(0.9))
            }
        }
        .clipShape(tile)
        .overlay(tile.strokeBorder(held == item.id ? Theme.blue : Theme.borderSoft, lineWidth: Theme.borderWidth))
        .opacity(item.dimmed ? 0.45 : 1)
        .overlay {
            if item.busy {
                ProgressView().tint(Theme.blue).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.surface.opacity(0.55), in: tile)
            }
        }
        .matchedTransitionSource(id: item.id, in: space)
        .contentShape(tile)
        .onTapGesture { if held == nil, opens { opened = Opened(id: item.id) } }
        .gesture(HoldAndDrag(isOn: reorders && item.movable && !item.busy) { phase, point in hold(item, phase, at: point) })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.caption ?? "\(label) \(index + 1)")
        .accessibilityAddTraits(opens ? [.isButton, .isImage] : .isImage)
        .accessibilityActions {
            if reorders && item.movable {
                if index > 0, items[index - 1].movable { Button(L("Move before")) { onMove?(item.id, items[index - 1].id) } }
                if index < items.count - 1, items[index + 1].movable { Button(L("Move after")) { onMove?(item.id, items[index + 1].id) } }
            }
        }
        .overlay(alignment: .topLeading) {
            if reorders && item.movable && held != item.id {
                Text("\(items.prefix(index + 1).count(where: \.movable))")
                    .font(.brandText(12, weight: .heavy))
                    .foregroundStyle(Theme.surface)
                    .contentTransition(.identity)
                    .frame(width: 24, height: 24)
                    .background(Theme.inkStrong, in: Circle())
                    .padding(6)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topTrailing) {
            if !item.busy && !disabled && held != item.id {
                Button { onRemove(item.id) } label: {
                    Glyph(item.removeIcon, size: 13)
                        .foregroundStyle(Theme.surface)
                        .frame(width: 26, height: 26)
                        .background(Theme.inkStrong, in: Circle())
                        .overlay(Circle().strokeBorder(Theme.surface, lineWidth: Theme.borderWidth))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
                .accessibilityLabel(item.removeLabel ?? LF("Remove photo %d", index + 1))
            }
        }
        .scaleEffect(held == item.id ? 1.08 : 1)
        .shadow(color: .black.opacity(held == item.id ? 0.25 : 0), radius: 14, y: 8)
    }

    private var addTile: some View {
        Button {
            if CameraPicker.available { choosing = true } else { library = true }
        } label: {
            VStack(spacing: 4) {
                if adding || loading {
                    ProgressView().tint(shownHue.ink)
                } else {
                    Glyph("image-plus", size: 24).foregroundStyle(shownHue.ink)
                }
                Text(L("Add a photo")).font(Theme.text(13, weight: .bold)).foregroundStyle(Theme.inkStrong)
                Text(LF("%d of %d", items.count, max)).font(Theme.text(12, weight: .semibold)).foregroundStyle(Theme.inkSoft).monospacedDigit()
            }
            .multilineTextAlignment(.center)
            .padding(4)
            .frame(width: side, height: side)
            .background(Theme.wash(shownHue.color, 10), in: tile)
            .overlay(tile.strokeBorder(Theme.mix(shownHue.color, 70, with: Theme.borderSoft), style: StrokeStyle(lineWidth: Theme.borderWidth, dash: [5, 4])))
            .contentShape(tile)
        }
        .buttonStyle(.plain)
        .disabled(adding || loading)
    }
}

extension FormPhotos where Face == FormPhotoFace, Extra == EmptyView {
    /// Pictures only: each square its image or URL.
    init(label: String, items: [FormPhotoItem], max: Int, adding: Bool = false, disabled: Bool = false, hue: Hue? = nil,
         onAdd: @escaping ([Data]) -> Void, onRemove: @escaping (String) -> Void, onMove: ((String, String) -> Void)? = nil) {
        self.init(label: label, items: items, max: max, adding: adding, disabled: disabled, hue: hue, onAdd: onAdd, onRemove: onRemove, onMove: onMove,
                  face: { FormPhotoFace(item: $0) }, extra: { EmptyView() })
    }
}

/// A square's picture: its image, else its URL.
struct FormPhotoFace: View {
    let item: FormPhotoItem
    var body: some View { PhotoPicture(image: item.image, url: item.url, load: item.load, fills: true) }
}

/// Take one, or choose several: the first square's drawer.
private struct AddPhotosDrawer: View {
    let left: Int
    let onImage: (UIImage) -> Void
    let onPicked: ([PhotosPickerItem]) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var picked: [PhotosPickerItem] = []
    @State private var library = false
    @State private var camera = false
    @State private var bodySize = CGSize(width: 0, height: 200)

    var body: some View {
        ProviderModal(title: L("Add photos"), subtitle: left == 1 ? L("One more fits.") : LF("You can add up to %d.", left)) {
            PhotoSources(onCamera: { camera = true }, onLibrary: { library = true })
                .onGeometryChange(for: CGSize.self) { $0.size } action: { bodySize = $0 }
        }
        .presentationDetents([.height(bodySize.height + 114 + (bodySize.width >= 460 ? 32 : 0))])
        .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: Swift.max(1, left), selectionBehavior: .ordered, matching: .images)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { image in
                onImage(image)
                dismiss()
            }
            .ignoresSafeArea()
        }
        .onChange(of: picked) { _, chosen in
            guard !chosen.isEmpty else { return }
            onPicked(chosen)
            dismiss()
        }
    }
}

/// Hold, then drag: UIKit's long press, so a quick swipe over a photo still scrolls the page.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    enum Phase { case began, moved, ended }
    let isOn: Bool
    let onPhase: (Phase, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let press = UILongPressGestureRecognizer()
        press.minimumPressDuration = 0.25
        press.isEnabled = isOn
        return press
    }

    func updateUIGestureRecognizer(_ press: UILongPressGestureRecognizer, context: Context) {
        press.isEnabled = isOn
    }

    func handleUIGestureRecognizerAction(_ press: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named("photos"))
        switch press.state {
        case .began: onPhase(.began, point)
        case .changed: onPhase(.moved, point)
        case .ended, .cancelled, .failed: onPhase(.ended, point)
        default: break
        }
    }
}

/// Moves one entry to the place of another.
extension Array where Element: Identifiable {
    mutating func move(_ from: Element.ID, to: Element.ID) {
        guard let source = firstIndex(where: { $0.id == from }), let target = firstIndex(where: { $0.id == to }), source != target else { return }
        insert(remove(at: source), at: target)
    }
}
