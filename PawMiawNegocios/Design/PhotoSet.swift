import SwiftUI
import UIKit

//  Several photos of one thing: a room, a report card, a visit's note (web
//  `photos/photo-set.tsx` and `lib/photo-list.ts`). The first is the cover.

enum PhotoSet {
    /// At most this many (the server's PHOTO_LIST_MAX).
    static let max = 6

    /// Every photo in order. An older server sends only the first, as `photoUrl`.
    nonisolated static func of(_ photos: [String]?, _ first: String?) -> [String] {
        photos ?? [first].compactMap { $0?.nonEmpty }
    }

    /// Several files of one request, in order.
    static func files(_ items: [PhotoSetItem]) -> [API.UploadFile] {
        items.compactMap(\.data).enumerated().map { index, data in
            API.UploadFile(field: "photos", fileName: "photo-\(index + 1).jpg", mimeType: "image/jpeg", data: data)
        }
    }

    /// Saves the photos as the form leaves them: new ones up, the ones taken out removed, in order.
    /// Nothing is removed before the new ones are safe, unless there is no room for them until it is.
    static func save(before: [String], items: [PhotoSetItem],
                     add: ([API.UploadFile]) async throws -> [String], order: ([String]) async throws -> [String]) async throws {
        let files = files(items)
        var now = before
        if !files.isEmpty {
            if before.count + files.count > max { now = try await order(items.compactMap(\.url)) }
            now = try await add(files)
        }
        var added = Array(now.suffix(files.count))
        let wanted = items.compactMap { item in item.url ?? (added.isEmpty ? nil : added.removeFirst()) }
        if wanted != now { _ = try await order(wanted) }
    }
}

/// A photo of a form: one already saved (`url`), or a new one still to upload (`data`).
struct PhotoSetItem: Identifiable, Equatable {
    let id: String
    var url: String?
    var data: Data?
    var image: UIImage?

    init(url: String) { id = url; self.url = url }
    init(data: Data) { id = UUID().uuidString; self.data = data; image = UIImage(data: data) }

    static func == (left: PhotoSetItem, right: PhotoSetItem) -> Bool { left.id == right.id }
}

/// Up to six photos: open, take out, hold and drag into order.
struct PhotoSetField: View {
    @Binding var items: [PhotoSetItem]
    var disabled: Bool = false

    var body: some View {
        FormPhotos(label: L("Photo"),
                   items: items.map { FormPhotoItem(id: $0.id, image: $0.image, url: $0.url) },
                   max: PhotoSet.max,
                   disabled: disabled,
                   onAdd: { added in items.append(contentsOf: added.prefix(Swift.max(0, PhotoSet.max - items.count)).map { PhotoSetItem(data: $0) }) },
                   onRemove: { id in items.removeAll { $0.id == id } },
                   onMove: { from, to in items.move(from, to: to) })
    }
}

/// The photos of a report card or a note across its whole width: one is large, two or four go in
/// pairs, the rest three to a row. Each opens whole, and swipes to the others in the list.
struct SavedPhotos: View {
    let urls: [String]
    /// Every photo of the list these are in, theirs among them.
    var among: [String] = []
    var height: CGFloat = 220

    private var rows: [[String]] {
        switch urls.count {
        case 0: []
        case 1, 2, 3: [urls]
        case 4, 5: [Array(urls.prefix(2)), Array(urls.dropFirst(2))]
        default: stride(from: 0, to: urls.count, by: 3).map { Array(urls[$0..<min($0 + 3, urls.count)]) }
        }
    }

    var body: some View {
        if !urls.isEmpty {
            VStack(spacing: 3) {
                ForEach(rows, id: \.self) { row in
                    HStack(spacing: 3) {
                        ForEach(row, id: \.self) { url in
                            PhotoThumb(url: url, among: among.isEmpty ? urls : among) {
                                Color.clear
                                    .frame(maxWidth: .infinity).frame(height: urls.count == 1 ? height : row.count == 2 ? height * 0.75 : height * 0.55)
                                    .overlay { PhotoPicture(url: url, fills: true) }
                                    .background(Theme.surfaceMuted)
                                    .clipped()
                            }
                        }
                    }
                }
            }
        }
    }
}
