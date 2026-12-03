import SwiftUI
import UIKit
import AssetCatalogKit

/// Transparency checkerboard drawn behind rendition previews.
struct Checkerboard: View {
    var square: CGFloat = 9
    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(white: 0.13)))
            let columns = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<max(rows, 1) {
                for column in 0..<max(columns, 1) where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * square,
                                      y: CGFloat(row) * square,
                                      width: square,
                                      height: square)
                    context.fill(Path(rect), with: .color(Color(white: 0.185)))
                }
            }
        }
        .drawingGroup()
    }
}

/// Lazily loaded rendition preview (image or colour).
struct RenditionThumbnail: View {
    let rendition: Rendition
    var maxPixel: CGFloat = 280
    var contentMode: ContentMode = .fit
    @State private var image: UIImage?
    @State private var color: UIColor?
    @State private var failed = false

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: contentMode)
            } else if let color {
                Rectangle().fill(Color(uiColor: color))
            } else if failed {
                Image(systemName: rendition.type.symbolName)
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.white.opacity(0.22))
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(.white.opacity(0.5))
            }
        }
        .task(id: rendition.identity) {
            image = nil
            color = nil
            failed = false
            if let ui = await loadThumbnail() {
                image = ui
            } else if let c = await loadColor() {
                color = c
            } else {
                failed = true
            }
        }
    }

    private func loadThumbnail() async -> UIImage? {
        await withCheckedContinuation { continuation in
            CatalogService.shared.thumbnail(for: rendition, cacheKey: rendition.identity, maxPixel: maxPixel) { image in
                continuation.resume(returning: image)
            }
        }
    }

    private func loadColor() async -> UIColor? {
        await withCheckedContinuation { continuation in
            CatalogService.shared.color(for: rendition) { color in
                continuation.resume(returning: color)
            }
        }
    }
}

/// Small square preview used in list rows (also handles missing thumbnails).
struct DocumentThumbnail: View {
    let image: UIImage?
    var size: CGFloat = 54

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .fill(Color.white.opacity(0.06))
            Checkerboard(square: 7)
                .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .padding(7)
            } else {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: size * 0.34, weight: .regular))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(.white.opacity(0.14), lineWidth: 0.8)
        )
    }
}

extension UIColor {
    var hexString: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02X%02X%02X", Int(r * 255), Int(g * 255), Int(b * 255))
    }
}
