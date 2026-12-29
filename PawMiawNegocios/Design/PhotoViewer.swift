//
//  PhotoViewer.swift
//  PawMiawNegocios
//
//  Photos whole, on black: swipe from one to the next, pinch or double-tap to see closer, the row of
//  small ones under it, and swipe down (or Close) to leave. In a form it can also take one out or put
//  it first. `PhotoThumb` is any photo of a page that opens it.
//

import SwiftUI
import UIKit

/// One of the viewer's photos.
struct ViewedPhoto: Identifiable {
    let id: String
    var image: UIImage? = nil
    var url: String? = nil
    /// Reads it where an address alone is not enough (a record's file).
    var load: (() async -> UIImage?)? = nil
    var caption: String? = nil
    var removable = false
    var movable = false
}

struct PhotoViewer: View {
    let photos: [ViewedPhoto]
    let start: String
    var onRemove: ((String) -> Void)? = nil
    /// Puts a photo in the first place.
    var onFirst: ((String) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var shown: String?

    private var current: String { shown ?? start }
    private var index: Int { photos.firstIndex { $0.id == current } ?? 0 }
    private var photo: ViewedPhoto? { photos.indices.contains(index) ? photos[index] : nil }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                if photos.count > 1 {
                    Text(LF("%d of %d", index + 1, photos.count)).font(Theme.text(15, weight: .bold)).foregroundStyle(.white).monospacedDigit()
                }
                HStack {
                    Spacer()
                    Button { dismiss() } label: {
                        Text(L("Close")).font(Theme.text(15, weight: .bold)).foregroundStyle(.white).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20)
            .frame(height: 52)

            TabView(selection: Binding(get: { current }, set: { shown = $0 })) {
                ForEach(photos) { photo in
                    PhotoZoom(photo: photo).tag(photo.id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))

            VStack(spacing: 14) {
                if let caption = photo?.caption?.nonEmpty {
                    Text(caption).font(Theme.text(14, weight: .semibold)).foregroundStyle(.white.opacity(0.85)).lineLimit(2).multilineTextAlignment(.center)
                }
                if photos.count > 1 { strip }
                if let photo, (onRemove != nil && photo.removable) || (onFirst != nil && photo.movable && index > 0) {
                    HStack(spacing: 10) {
                        if let onFirst, photo.movable, index > 0 {
                            action(L("Put first"), icon: "arrow-left") { onFirst(photo.id) }
                        }
                        if let onRemove, photo.removable {
                            action(L("Delete"), icon: "trash-2", tint: Theme.coralText) { remove(photo, onRemove) }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
        }
        .background(Color.black.ignoresSafeArea())
        .environment(\.colorScheme, .dark)
        .statusBarHidden()
        .onChange(of: photos.isEmpty) { _, none in if none { dismiss() } }
    }

    private var strip: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(photos.enumerated()), id: \.element.id) { place, photo in
                        Button { withAnimation(.easeInOut(duration: 0.25)) { shown = photo.id } } label: {
                            ZStack {
                                Color.white.opacity(0.12)
                                PhotoPicture(image: photo.image, url: photo.url, load: photo.load, fills: true)
                            }
                                .frame(width: 52, height: 52)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(.white, lineWidth: photo.id == current ? 3 : 0))
                                .opacity(photo.id == current ? 1 : 0.55)
                        }
                        .buttonStyle(.plain)
                        .id(photo.id)
                        .accessibilityLabel(LF("Photo %d", place + 1))
                    }
                }
                .frame(minWidth: 0)
            }
            .scrollIndicators(.hidden)
            .defaultScrollAnchor(.center, for: .alignment)
            .frame(height: 52)
            .onChange(of: current) { _, id in withAnimation { scroll.scrollTo(id, anchor: .center) } }
        }
    }

    private func action(_ title: String, icon: String, tint: Color = .white, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            HStack(spacing: 8) {
                Glyph(icon, size: 18)
                Text(title).font(Theme.text(15, weight: .bold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(.white.opacity(0.14), in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    /// The next one takes its place; after the last, it closes.
    private func remove(_ photo: ViewedPhoto, _ onRemove: (String) -> Void) {
        let next = photos.indices.contains(index + 1) ? photos[index + 1].id : photos.indices.contains(index - 1) ? photos[index - 1].id : nil
        if let next { shown = next }
        onRemove(photo.id)
    }
}

/// A photo from memory or its address.
struct PhotoPicture: View {
    var image: UIImage? = nil
    var url: String? = nil
    var load: (() async -> UIImage?)? = nil
    var fills = false
    @State private var loaded: UIImage?

    var body: some View {
        if let image = image ?? loaded {
            Color.clear.overlay { shown(Image(uiImage: image)) }.clipped()
        } else if let load {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity).task { loaded = await load() }
        } else if let url = APIConfig.assetURL(url) {
            Color.clear.overlay {
                AsyncImage(url: url) { phase in
                    if let image = phase.image { shown(image) }
                    else if phase.error != nil { Glyph("image-off", size: 22).foregroundStyle(Theme.inkSoft) }
                    else { ProgressView() }
                }
            }
            .clipped()
        }
    }

    @ViewBuilder private func shown(_ image: Image) -> some View {
        if fills { image.resizable().scaledToFill() } else { image.resizable().scaledToFit() }
    }
}

/// One photo of the viewer: whole, and closer with two fingers or a double tap.
private struct PhotoZoom: View {
    let photo: ViewedPhoto
    @State private var loaded: UIImage?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image = photo.image ?? loaded {
                ZoomingImage(image: image)
            } else if failed {
                VStack(spacing: 8) {
                    Glyph("image-off", size: 28)
                    Text(L("The photo could not be opened.")).font(Theme.text(14, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.8))
            } else {
                ProgressView().tint(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(photo.caption ?? L("The photo"))
        .task(id: photo.id) {
            guard photo.image == nil, loaded == nil else { return }
            if let load = photo.load {
                loaded = await load()
            } else if let url = APIConfig.assetURL(photo.url) {
                loaded = (try? await URLSession.shared.data(from: url).0).flatMap { UIImage(data: $0) }
            }
            if Task.isCancelled { return }
            failed = loaded == nil
        }
    }
}

private struct ZoomingImage: UIViewRepresentable {
    let image: UIImage

    func makeCoordinator() -> Coordinator { Coordinator(shown: image) }

    func makeUIView(context: Context) -> Zoom {
        let view = Zoom(image: image)
        view.delegate = context.coordinator
        let twice = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.zoom(_:)))
        twice.numberOfTapsRequired = 2
        view.addGestureRecognizer(twice)
        return view
    }

    func updateUIView(_ view: Zoom, context: Context) {
        guard context.coordinator.shown !== image else { return }
        context.coordinator.shown = image
        view.picture.image = image.onWhite()
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var shown: UIImage?
        init(shown: UIImage) { self.shown = shown }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { (scrollView as? Zoom)?.picture }

        @objc func zoom(_ tap: UITapGestureRecognizer) {
            guard let view = tap.view as? Zoom else { return }
            if view.zoomScale > 1 {
                view.setZoomScale(1, animated: true)
            } else {
                let at = tap.location(in: view.picture)
                let size = CGSize(width: view.bounds.width / 2.5, height: view.bounds.height / 2.5)
                view.zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: true)
            }
        }
    }

    final class Zoom: UIScrollView {
        let picture: UIImageView
        private var laidOut: CGSize = .zero

        init(image: UIImage) {
            picture = UIImageView(image: image.onWhite())
            super.init(frame: .zero)
            picture.contentMode = .scaleAspectFit
            addSubview(picture)
            maximumZoomScale = 5
            showsHorizontalScrollIndicator = false
            showsVerticalScrollIndicator = false
            contentInsetAdjustmentBehavior = .never
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard bounds.size != laidOut else { return }
            laidOut = bounds.size
            zoomScale = 1
            picture.frame = CGRect(origin: .zero, size: bounds.size)
            contentSize = bounds.size
        }
    }
}

private extension UIImage {
    /// A logo with a clear background would be lost on the black.
    func onWhite() -> UIImage {
        guard let alpha = cgImage?.alphaInfo, ![.none, .noneSkipFirst, .noneSkipLast].contains(alpha) else { return self }
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            draw(at: .zero)
        }
    }
}

/// A photo of a page: a tap opens it whole, with the others shown beside it (`among`) one swipe away.
struct PhotoThumb<Label: View>: View {
    let url: String
    var among: [String] = []
    var name: String = L("The photo")
    @ViewBuilder let label: () -> Label

    @State private var open = false
    @Namespace private var space

    var body: some View {
        Button { open = true } label: { label().contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .matchedTransitionSource(id: url, in: space)
            .accessibilityLabel(name)
            .accessibilityHint(L("Opens it whole"))
            .fullScreenCover(isPresented: $open) {
                PhotoViewer(photos: (among.isEmpty ? [url] : among).map { ViewedPhoto(id: $0, url: $0) }, start: url)
                    .navigationTransition(.zoom(sourceID: url, in: space))
            }
    }
}
