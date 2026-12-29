import SwiftUI
import UIKit
import AssetCatalogKit

/// Transparency checkerboard drawn behind rendition previews.
struct Checkerboard: View {
    var square: CGFloat = 9
    @Environment(\.colorScheme) private var scheme

    private var base: Color {
        scheme == .dark ? Color(white: 0.13) : Color(white: 0.93)
    }

    private var tile: Color {
        scheme == .dark ? Color(white: 0.185) : Color(white: 0.83)
    }

    var body: some View {
        Canvas { context, size in
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(base))
            let columns = Int(ceil(size.width / square))
            let rows = Int(ceil(size.height / square))
            for row in 0..<max(rows, 1) {
                for column in 0..<max(columns, 1) where (row + column) % 2 == 0 {
                    let rect = CGRect(x: CGFloat(column) * square,
                                      y: CGFloat(row) * square,
                                      width: square,
                                      height: square)
                    context.fill(Path(rect), with: .color(tile))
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
                    .foregroundStyle(Theme.textTertiary)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .tint(Theme.textTertiary)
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
                .fill(Theme.controlFill)
            if let image {
                // Full-bleed iOS icon shape: no transparency checkerboard,
                // no inset padding — cropped to the squircle like the
                // home screen renders it.
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
            } else {
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: size * 0.34, weight: .regular))
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(width: size, height: size)
        .overlay(
            RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
                .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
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
