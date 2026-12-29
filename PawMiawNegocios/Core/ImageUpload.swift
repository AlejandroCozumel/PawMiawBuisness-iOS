//
//  ImageUpload.swift
//  PawMiawNegocios
//
//  A picked or taken photo, ready for the server: at most 1600 px on its
//  long side, JPEG, under the server's size limit.
//

import SwiftUI
import PhotosUI
import UIKit

enum ImageUpload {
    /// The server refuses images over 3 MB.
    static let maxBytes = 3 * 1024 * 1024

    static func jpeg(_ image: UIImage, maxSide: CGFloat = 1600, maxBytes: Int = ImageUpload.maxBytes) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = longest > maxSide ? maxSide / longest : 1
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        // A see-through logo gets white behind it, not black.
        format.opaque = true
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        var quality: CGFloat = 0.85
        var out = resized.jpegData(compressionQuality: quality)
        while let current = out, current.count > maxBytes, quality > 0.3 {
            quality -= 0.15
            out = resized.jpegData(compressionQuality: quality)
        }
        return out
    }

    static func jpeg(from data: Data, maxSide: CGFloat = 1600) -> Data? {
        UIImage(data: data).flatMap { jpeg($0, maxSide: maxSide) }
    }

    /// A PhotosPicker item as upload-ready JPEG data.
    static func load(_ item: PhotosPickerItem?) async -> Data? {
        guard let item, let data = try? await item.loadTransferable(type: Data.self) else { return nil }
        return jpeg(from: data)
    }

    /// A PhotosPicker item to be placed or turned before it is used: upright, and no bigger than needed.
    static func image(_ item: PhotosPickerItem?) async -> UIImage? {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return nil }
        return image.upright(maxSide: 2400)
    }

    /// Sends it as the multipart field the endpoint names (`photo`, `file`, `logo`…).
    static func upload<T: Decodable>(_ data: Data, to path: String, field: String = "photo", method: String = "POST", fields: [String: String] = [:]) async throws -> T {
        try await API.upload(path, method: method, fileField: field, fileName: "\(field).jpg", mimeType: "image/jpeg", fileData: data, fields: fields)
    }
}

extension UIImage {
    /// Drawn the way it is seen, its long side at most `maxSide` points.
    func upright(maxSide: CGFloat) -> UIImage {
        let pixels = CGSize(width: size.width * scale, height: size.height * scale)
        let down = min(1, maxSide / max(pixels.width, pixels.height, 1))
        if down == 1, imageOrientation == .up, scale == 1 { return self }
        let out = CGSize(width: (pixels.width * down).rounded(), height: (pixels.height * down).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: out, format: format).image { _ in draw(in: CGRect(origin: .zero, size: out)) }
    }
}

/// A photo being chosen in a form: the new one (and its preview), or the saved one removed.
struct PhotoDraft: Equatable {
    var data: Data? = nil
    var preview: UIImage? = nil
    /// The saved photo is to be removed on save.
    var removed = false
    /// The whole photo it was cut from and the part kept, to place it again.
    var original: UIImage? = nil
    var placement: CGRect? = nil

    var isEmpty: Bool { data == nil && !removed }
}
