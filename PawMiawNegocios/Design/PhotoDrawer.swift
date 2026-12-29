//
//  PhotoDrawer.swift
//  PawMiawNegocios
//
//  Choosing one photo (the owner, 29 Dec 2026; the same on Android and the web).
//
//  - Nothing yet: two big buttons, the camera and your photos.
//  - A new one: large, as it will be seen. Drag and pinch place it inside the circle or the square
//    (a report's photo is never cut); Turn, Change and Delete under it, and "Use this photo".
//  - The saved one: large, with Change and Delete.
//
//  `PhotoSources` is the first step alone, for the places that take several.
//

import SwiftUI
import PhotosUI
import UIKit

/// How much of a photo a field keeps.
enum PhotoCut: Equatable {
    /// A face: placed in a circle.
    case circle
    /// A product: placed in a square.
    case square
    /// A logo: placed in a square, and it may be smaller than it (white around it).
    case logo
    /// All of it (a report's photo, a room, a place).
    case whole

    var places: Bool { self != .whole }
}

/// Where a photo was placed: the part of it that is kept, in fractions of its size.
final class PhotoPlacement: Equatable {
    var rect: CGRect?
    init(_ rect: CGRect? = nil) { self.rect = rect }
    static func == (one: PhotoPlacement, other: PhotoPlacement) -> Bool { one.rect == other.rect }
}

struct PhotoDrawer: View {
    let title: String
    var currentURL: String? = nil
    @Binding var draft: PhotoDraft
    var cut: PhotoCut = .whole
    /// The saved photo can go from here.
    var allowsRemove = true
    var removeSavedTitle: String? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var placement = PhotoPlacement()
    /// Something was chosen, turned or moved and not used yet.
    @State private var changed = false
    @State private var choosing = false
    @State private var item: PhotosPickerItem?
    @State private var library = false
    @State private var camera = false
    @State private var loading = false
    @State private var bodySize = CGSize(width: 0, height: 420)

    private var saved: String? { draft.removed ? nil : currentURL?.nonEmpty }
    private var asksWhere: Bool { choosing || (image == nil && saved == nil) }
    private var placing: Bool { image != nil && !asksWhere }
    /// On a wide drawer the tools go beside the photo, so all of it fits.
    private var beside: Bool { bodySize.width >= 460 }
    private var canGoBack: Bool { choosing && (image != nil || saved != nil) }

    var body: some View {
        let back: (() -> Void)? = canGoBack ? { choosing = false } : nil
        let ready: (() -> Void)? = placing ? { use() } : nil
        return ProviderModal(title: title, isDirty: changed, primaryTitle: placing ? L("Use this photo") : nil,
                             cancelTitle: image == nil && !asksWhere ? L("Close") : L("Cancel"),
                             onBack: back, primaryIcon: "check", onPrimary: ready) {
            Group {
                if asksWhere {
                    PhotoSources(busy: loading, onCamera: { camera = true }, onLibrary: { library = true })
                } else {
                    let shape = beside ? AnyLayout(HStackLayout(alignment: .center, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                    shape {
                        preview.frame(maxWidth: .infinity)
                        tools
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { bodySize = $0 }
        }
        .presentationDetents([.height(bodySize.height + (placing ? 168 : 92) + (beside ? 32 : 0))])
        .photosPicker(isPresented: $library, selection: $item, matching: .images)
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { take($0.upright(maxSide: 2400)) }.ignoresSafeArea()
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            loading = true
            Task {
                defer { loading = false; item = nil }
                take(await ImageUpload.image(picked))
            }
        }
        .onAppear {
            guard image == nil, let kept = draft.original ?? draft.preview else { return }
            image = kept
            placement = PhotoPlacement(draft.placement)
        }
    }

    // MARK: The photo

    @ViewBuilder private var preview: some View {
        if let image {
            if cut.places {
                PhotoPlacer(image: image, placement: placement, mayShrink: cut == .logo) { changed = true }
                    .aspectRatio(1, contentMode: .fit)
                    .overlay { PhotoMask(circle: cut == .circle) }
                    .clipShape(frame)
                    .overlay { if cut == .logo { frame.strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth) } }
                    .overlay(alignment: .bottom) {
                        Text(L("Drag and pinch to place it"))
                            .font(Theme.text(13, weight: .bold)).foregroundStyle(.white)
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(.bottom, 12)
                            .allowsHitTesting(false)
                            .opacity(changed && placement.rect != nil ? 0 : 1)
                    }
                    .id(ObjectIdentifier(image))
                    .accessibilityElement()
                    .accessibilityLabel(L("The photo"))
                    .accessibilityHint(L("Drag and pinch to place it"))
            } else {
                Image(uiImage: image).resizable().scaledToFit()
                    .clipShape(frame)
                    .frame(maxWidth: .infinity, maxHeight: 460)
                    .accessibilityLabel(L("The photo"))
            }
        } else if let saved {
            PhotoPicture(url: saved, fills: cut == .circle || cut == .square)
                .frame(maxWidth: .infinity)
                .aspectRatio(1, contentMode: .fit)
                .background(Theme.surfaceMuted)
                .overlay { if cut == .circle { PhotoMask(circle: true) } }
                .clipShape(frame)
                .accessibilityLabel(L("The photo"))
        }
    }

    private var frame: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous) }

    private var tools: some View {
        let shape = beside ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return shape {
            if image != nil {
                PhotoTool(title: L("Turn"), icon: "rotate-cw") { turn() }
            }
            PhotoTool(title: L("Change"), icon: "images", busy: loading) {
                if CameraPicker.available { choosing = true } else { library = true }
            }
            if canRemove {
                PhotoTool(title: image == nil ? (removeSavedTitle ?? L("Delete")) : L("Delete"), icon: "trash-2", tint: Theme.coralText) { remove() }
            }
        }
        .frame(width: beside ? 124 : nil)
    }

    private var canRemove: Bool { image != nil ? draft.preview != nil : allowsRemove }

    // MARK: What each does

    private func take(_ picked: UIImage?) {
        guard let picked else {
            Toast.error(L("That photo could not be read. Try another one."))
            return
        }
        image = picked
        placement = PhotoPlacement()
        changed = true
        choosing = false
    }

    private func turn() {
        guard let image else { return }
        self.image = image.turnedRight()
        placement = PhotoPlacement()
        changed = true
    }

    private func use() {
        guard let image else { return }
        let kept = cut.places ? image.kept(placement.rect ?? (cut == .logo ? image.wholeSquare : image.centredSquare)) : image
        guard let data = ImageUpload.jpeg(kept) else {
            Toast.error(L("That photo could not be read. Try another one."))
            return
        }
        var next = PhotoDraft(data: data, preview: UIImage(data: data))
        next.original = image
        next.placement = placement.rect
        draft = next
        changed = false
        dismiss()
    }

    /// The new one goes back out; the saved one goes when the form is saved.
    private func remove() {
        let wasNew = image != nil
        draft = PhotoDraft()
        if !wasNew { draft.removed = true }
        changed = false
        dismiss()
    }
}

/// Where the photo comes from: the camera (where there is one) and your photos.
struct PhotoSources: View {
    var busy = false
    let onCamera: () -> Void
    let onLibrary: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            if CameraPicker.available { source(L("Take a photo"), icon: "camera", hue: .sky, action: onCamera) }
            source(L("Choose from your photos"), icon: "images", hue: .lavender, action: onLibrary)
        }
        .disabled(busy)
    }

    private func source(_ title: String, icon: String, hue: Hue, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 12) {
                ZStack {
                    if busy && icon == "images" { ProgressView().tint(hue.ink) } else { Glyph(icon, size: 28).foregroundStyle(hue.ink) }
                }
                .frame(width: 64, height: 64)
                .background(Theme.wash(hue.color, 45), in: Circle())
                Text(title).font(Theme.text(15, weight: .bold)).foregroundStyle(Theme.inkStrong).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 156)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous).strokeBorder(Theme.borderSoft, lineWidth: Theme.borderWidth))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// One of the things to do with the photo, under it.
struct PhotoTool: View {
    let title: String
    let icon: String
    var tint: Color = Theme.inkStrong
    var busy = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                ZStack { if busy { ProgressView() } else { Glyph(icon, size: 20) } }.frame(height: 22)
                Text(title).font(Theme.text(13, weight: .bold)).lineLimit(2).multilineTextAlignment(.center)
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 64)
            .background(Theme.surfaceMuted, in: RoundedRectangle(cornerRadius: Theme.boxRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

/// What falls outside the circle, faded; a ring where the photo ends.
private struct PhotoMask: View {
    let circle: Bool

    var body: some View {
        GeometryReader { proxy in
            if circle {
                let ring = CGRect(origin: .zero, size: proxy.size).insetBy(dx: 6, dy: 6)
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: proxy.size))
                    path.addEllipse(in: ring)
                }
                .fill(Theme.surface.opacity(0.78), style: FillStyle(eoFill: true))
                Circle().path(in: ring).stroke(.white, lineWidth: 3)
            }
        }
        .allowsHitTesting(false)
    }
}

/// The photo inside its frame, moved with a finger and made bigger with two (or a double tap): what the
/// frame shows is what is kept. UIKit's own scroll view, so it follows the hand and springs back.
struct PhotoPlacer: UIViewRepresentable {
    let image: UIImage
    let placement: PhotoPlacement
    /// It may be smaller than the frame (a logo).
    var mayShrink = false
    let onMove: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(placement: placement, onMove: onMove) }

    func makeUIView(context: Context) -> Frame {
        let view = Frame(image: image, mayShrink: mayShrink, start: placement.rect)
        view.delegate = context.coordinator
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.zoom(_:)))
        twice.numberOfTapsRequired = 2
        view.addGestureRecognizer(twice)
        return view
    }

    func updateUIView(_ view: Frame, context: Context) {
        context.coordinator.onMove = onMove
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        let placement: PhotoPlacement
        var onMove: () -> Void
        init(placement: PhotoPlacement, onMove: @escaping () -> Void) { self.placement = placement; self.onMove = onMove }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? Frame)?.picture }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { read(scrollView) }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { (scrollView as? Frame)?.centre(); read(scrollView) }
        func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate: Bool) { onMove() }
        func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) { onMove() }

        private func read(_ scrollView: UIScrollView) {
            guard let frame = scrollView as? Frame, frame.ready else { return }
            placement.rect = frame.kept
        }

        @objc func zoom(_ tap: UITapGestureRecognizer) {
            guard let frame = tap.view as? Frame else { return }
            if frame.zoomScale > frame.fill * 1.05 {
                frame.setZoomScale(frame.fill, animated: true)
            } else {
                let at = tap.location(in: frame.picture)
                let side = frame.bounds.width / (frame.fill * 2)
                frame.zoom(to: CGRect(x: at.x - side / 2, y: at.y - side / 2, width: side, height: side), animated: true)
            }
            onMove()
        }
    }

    final class Frame: UIScrollView {
        let picture: UIImageView
        private let mayShrink: Bool
        private let start: CGRect?
        private(set) var fill: CGFloat = 1
        private(set) var ready = false
        private var laidOut: CGSize = .zero

        init(image: UIImage, mayShrink: Bool, start: CGRect?) {
            picture = UIImageView(image: image)
            self.mayShrink = mayShrink
            self.start = start
            super.init(frame: .zero)
            picture.frame = CGRect(origin: .zero, size: image.size)
            addSubview(picture)
            contentSize = image.size
            backgroundColor = mayShrink ? .white : .clear
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
            alwaysBounceVertical = true
            alwaysBounceHorizontal = true
            decelerationRate = .fast
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.width > 0, bounds.size != laidOut else { return }
            let before = ready ? kept : start
            laidOut = bounds.size
            ready = false
            let size = picture.image?.size ?? .init(width: 1, height: 1)
            fill = max(bounds.width / size.width, bounds.height / size.height)
            minimumZoomScale = mayShrink ? min(bounds.width / size.width, bounds.height / size.height) : fill
            maximumZoomScale = fill * 6
            if let before, before.width > 0 {
                zoomScale = min(maximumZoomScale, max(minimumZoomScale, bounds.width / (before.width * size.width)))
                centre()
                contentOffset = CGPoint(x: before.minX * size.width * zoomScale, y: before.minY * size.height * zoomScale)
            } else {
                zoomScale = minimumZoomScale
                centre()
                contentOffset = CGPoint(x: (size.width * zoomScale - bounds.width) / 2, y: (size.height * zoomScale - bounds.height) / 2)
            }
            ready = true
        }

        /// Smaller than the frame, it stays in the middle.
        func centre() {
            let x = max(0, (bounds.width - picture.frame.width) / 2), y = max(0, (bounds.height - picture.frame.height) / 2)
            contentInset = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        }

        /// What the frame shows, in fractions of the photo.
        var kept: CGRect {
            let size = picture.frame.size
            guard size.width > 0, size.height > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
            return CGRect(x: contentOffset.x / size.width, y: contentOffset.y / size.height, width: bounds.width / size.width, height: bounds.height / size.height)
        }
    }
}

extension UIImage {
    /// The largest square in its middle, in fractions.
    var centredSquare: CGRect {
        let side = min(size.width, size.height)
        return CGRect(x: (size.width - side) / 2 / size.width, y: (size.height - side) / 2 / size.height, width: side / size.width, height: side / size.height)
    }

    /// The square that holds all of it, in fractions (white where there is no photo).
    var wholeSquare: CGRect {
        let side = max(size.width, size.height)
        return CGRect(x: (size.width - side) / 2 / size.width, y: (size.height - side) / 2 / size.height, width: side / size.width, height: side / size.height)
    }

    /// Only the part inside `rect` (fractions of its size), at most 1600 px; white where there is no photo.
    func kept(_ rect: CGRect) -> UIImage {
        let width = rect.width * size.width, height = rect.height * size.height
        guard width > 0, height > 0 else { return self }
        let scale = min(1, 1600 / max(width, height))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let out = CGSize(width: (width * scale).rounded(), height: (height * scale).rounded())
        return UIGraphicsImageRenderer(size: out, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: out))
            draw(in: CGRect(x: -rect.minX * size.width * scale, y: -rect.minY * size.height * scale, width: size.width * scale, height: size.height * scale))
        }
    }

    /// A quarter turn to the right.
    func turnedRight() -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        return UIGraphicsImageRenderer(size: CGSize(width: size.height, height: size.width), format: format).image { context in
            context.cgContext.translateBy(x: size.height, y: 0)
            context.cgContext.rotate(by: .pi / 2)
            draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
