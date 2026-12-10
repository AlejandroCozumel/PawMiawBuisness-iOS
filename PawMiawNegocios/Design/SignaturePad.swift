//
//  SignaturePad.swift
//  PawMiawNegocios
//
//  Sign with a finger: the strokes become the PNG data URL the server keeps
//  (consents, closing a file, a prescription, the person's own signature).
//

import SwiftUI
import UIKit

struct SignaturePad: View {
    @Binding var strokes: [[CGPoint]]
    var placeholder: String = L("Sign here")
    /// A "Clear" link under the pad (screens with their own clear button leave it off).
    var showsClear: Bool = false
    /// The drawing's own size; the PNG is made at it. The box on screen always has this shape
    /// (about 330 × 154 on a phone), so what is saved is what was drawn, never stretched.
    static let size = CGSize(width: 600, height: 280)
    static let ink: CGFloat = 4.5
    /// The finger left the box: what it draws when it comes back is another stroke.
    @State private var isOutside = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            GeometryReader { proxy in
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white)
                    RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.borderStrong, lineWidth: Theme.borderWidth)
                    if strokes.isEmpty {
                        Text(placeholder).font(Theme.text(14)).foregroundStyle(Color(red: 102 / 255, green: 117 / 255, blue: 138 / 255))
                    }
                    Path { path in Self.draw(strokes, into: &path, scale: CGSize(width: proxy.size.width / Self.size.width, height: proxy.size.height / Self.size.height)) }
                        .stroke(Theme.navy, style: StrokeStyle(lineWidth: Self.ink * proxy.size.width / Self.size.width, lineCap: .round, lineJoin: .round))
                }
                // The ink stays in the box, as it does in the image that is saved.
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let point = CGPoint(x: value.location.x / Swift.max(proxy.size.width, 1) * Self.size.width,
                                                y: value.location.y / Swift.max(proxy.size.height, 1) * Self.size.height)
                            let inside = CGRect(origin: .zero, size: Self.size).contains(point)
                            if value.translation == .zero || strokes.isEmpty || (isOutside && inside) {
                                strokes.append([point])
                            } else if !isOutside {
                                strokes[strokes.count - 1].append(point)
                            }
                            isOutside = !inside
                        }
                        .onEnded { _ in isOutside = false }
                )
            }
            .aspectRatio(Self.size, contentMode: .fit)
            .frame(maxWidth: 480)
            if showsClear && !strokes.isEmpty {
                Button(L("Clear")) { strokes = [] }
                    .font(Theme.text(14, weight: .bold))
                    .foregroundStyle(Theme.blueText)
            }
        }
        .accessibilityLabel(L("Your signature"))
    }

    static func draw(_ strokes: [[CGPoint]], into path: inout Path, scale: CGSize) {
        for stroke in strokes {
            guard let first = stroke.first else { continue }
            path.move(to: CGPoint(x: first.x * scale.width, y: first.y * scale.height))
            if stroke.count == 1 { path.addLine(to: CGPoint(x: first.x * scale.width + 0.5, y: first.y * scale.height + 0.5)) }
            for point in stroke.dropFirst() { path.addLine(to: CGPoint(x: point.x * scale.width, y: point.y * scale.height)) }
        }
    }

    /// The signature as the server takes it: a PNG data URL (nil when nothing is drawn).
    static func pngDataURL(_ strokes: [[CGPoint]]) -> String? {
        guard let data = pngData(strokes) else { return nil }
        return "data:image/png;base64,\(data.base64EncodedString())"
    }

    /// The signature as PNG bytes, for a multipart upload.
    static func pngData(_ strokes: [[CGPoint]]) -> Data? {
        let points = strokes.reduce(0) { $0 + $1.count }
        guard points >= 2 else { return nil }
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            var path = Path()
            draw(strokes, into: &path, scale: CGSize(width: 1, height: 1))
            let bezier = UIBezierPath(cgPath: path.cgPath)
            bezier.lineWidth = ink
            bezier.lineCapStyle = .round
            bezier.lineJoinStyle = .round
            UIColor(red: 16 / 255, green: 34 / 255, blue: 59 / 255, alpha: 1).setStroke()
            bezier.stroke()
        }
        return image.pngData()
    }
}
