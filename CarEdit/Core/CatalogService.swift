import Foundation
import UIKit
import ImageIO
import AssetCatalogKit

/// All CoreUI work happens on one serial queue: the private catalog objects are not
/// documented as thread-safe, and mixing reads/writes across threads is a good way
/// to get a crash nobody can explain.
final class CatalogService {
    static let shared = CatalogService()

    let queue = DispatchQueue(label: "com.trollstorex.caredit.catalog", qos: .userInitiated)
    private let thumbnailCache = NSCache<NSString, UIImage>()
    private let fileThumbnailCache = NSCache<NSString, UIImage>()

    private init() {
        thumbnailCache.countLimit = 600
        fileThumbnailCache.countLimit = 64
    }

    // MARK: Loading

    func load(_ url: URL, completion: @escaping (Result<AssetCatalog, Error>) -> Void) {
        queue.async {
            let result = Result { try AssetCatalog(fileURL: url) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    // MARK: Thumbnails

    func thumbnail(for rendition: Rendition, cacheKey: String, maxPixel: CGFloat, completion: @escaping (UIImage?) -> Void) {
        let key = "\(cacheKey)|\(Int(maxPixel))" as NSString
        if let cached = thumbnailCache.object(forKey: key) {
            completion(cached)
            return
        }
        queue.async {
            let image: UIImage? = rendition.image.flatMap { Self.downscaled($0, maxPixel: maxPixel) }
            DispatchQueue.main.async {
                if let image { self.thumbnailCache.setObject(image, forKey: key) }
                completion(image)
            }
        }
    }

    func fileThumbnail(for url: URL, maxPixel: CGFloat = 240, completion: @escaping (UIImage?) -> Void) {
        let key = "\(url.path)#\(Self.modificationStamp(url))|\(Int(maxPixel))" as NSString
        if let cached = fileThumbnailCache.object(forKey: key) {
            completion(cached)
            return
        }
        queue.async {
            let image = Self.makeFileThumbnail(url: url, maxPixel: maxPixel)
            DispatchQueue.main.async {
                if let image { self.fileThumbnailCache.setObject(image, forKey: key) }
                completion(image)
            }
        }
    }

    private static func modificationStamp(_ url: URL) -> Int {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let stamp = (values?.contentModificationDate?.timeIntervalSince1970 ?? 0) + Double(values?.fileSize ?? 0)
        return Int(stamp)
    }

    private static func makeFileThumbnail(url: URL, maxPixel: CGFloat) -> UIImage? {
        guard let catalog = try? AssetCatalog(fileURL: url) else { return nil }
        let candidates = catalog.allRenditions.filter { $0.type == .icon || $0.type == .image }
        // Home preview prefers the AppIcon itself: largest light
        // (appearance 0) part-220 AppIcon rendition, then any icon,
        // then the largest image.
        let appIcons = candidates.filter {
            $0.type == .icon && $0.part == 220 && $0.appearanceID == 0
                && $0.assetName.lowercased().hasPrefix("appicon")
        }
        let icons = candidates.filter { $0.type == .icon && $0.part == 220 }
        let preferred = appIcons.max(by: { $0.pixelSize.width < $1.pixelSize.width })
            ?? icons.max(by: { $0.pixelSize.width < $1.pixelSize.width })
            ?? candidates.max(by: { $0.pixelSize.width < $1.pixelSize.width })
        guard let rendition = preferred, let image = rendition.image else { return nil }
        return downscaled(image, maxPixel: maxPixel)
    }

    static func downscaled(_ image: CGImage, maxPixel: CGFloat) -> UIImage? {
        let w = CGFloat(image.width)
        let h = CGFloat(image.height)
        guard w > 0, h > 0 else { return nil }
        let factor = min(1, maxPixel / max(w, h))
        let targetW = max(1, Int((w * factor).rounded()))
        let targetH = max(1, Int((h * factor).rounded()))

        guard let context = CGContext(
            data: nil,
            width: targetW,
            height: targetH,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return UIImage(cgImage: image)
        }
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        guard let out = context.makeImage() else { return UIImage(cgImage: image) }
        return UIImage(cgImage: out, scale: 1, orientation: .up)
    }

    func color(for rendition: Rendition, completion: @escaping (UIColor?) -> Void) {
        queue.async {
            let result = rendition.color.map { UIColor(cgColor: $0) }
            DispatchQueue.main.async { completion(result) }
        }
    }

    // MARK: Editing

    /// Replaces one rendition. CoreUI's mutable storage refuses some paths, so the edit is
    /// performed on a temporary copy which then atomically replaces the original.
    func replace(_ rendition: Rendition, in catalog: AssetCatalog, fileURL: URL, with image: UIImage,
                 completion: @escaping (Result<Void, Error>) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(.failure(StringError(L("无法读取所选图片"))))
            return
        }
        queue.async {
            let result = Result {
                try Self.mutateCopy(of: fileURL) { tmp in
                    try catalog.replace(rendition, with: cgImage, at: tmp)
                }
            }
            DispatchQueue.main.async {
                self.thumbnailCache.removeAllObjects()
                self.fileThumbnailCache.removeAllObjects()
                completion(result)
            }
        }
    }

    /// Adds (or overwrites) an iOS 18 appearance variant — the 深色 / 着色 home-screen
    /// icon — for `rendition`, cloned from its rendition key. Same temp-copy + atomic
    /// replace dance as `replace`, because CoreUI refuses some direct write paths.
    func addAppearanceVariant(of rendition: Rendition, variant: AppearanceVariant,
                              in catalog: AssetCatalog, fileURL: URL, with image: UIImage,
                              completion: @escaping (Result<Void, Error>) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(.failure(StringError(L("无法读取所选图片"))))
            return
        }
        queue.async {
            let result = Result {
                try Self.mutateCopy(of: fileURL) { tmp in
                    try catalog.addAppearanceVariant(of: rendition, variant: variant, image: cgImage, at: tmp)
                }
            }
            DispatchQueue.main.async {
                self.thumbnailCache.removeAllObjects()
                self.fileThumbnailCache.removeAllObjects()
                completion(result)
            }
        }
    }

    /// Adds the variant to every pixel-carrying icon rendition of the same asset
    /// (all idioms / sizes), writing the .car once. Completion returns how many
    /// renditions were written.
    func addAppearanceVariantToAsset(of rendition: Rendition, iconName: String? = nil, variant: AppearanceVariant,
                                     in catalog: AssetCatalog, fileURL: URL, with image: UIImage,
                                     completion: @escaping (Result<Int, Error>) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(.failure(StringError(L("无法读取所选图片"))))
            return
        }
        queue.async {
            let result = Result { () -> Int in
                var count = 0
                try Self.mutateCopy(of: fileURL) { tmp in
                    count = try catalog.addAppearanceVariantToAsset(of: rendition, iconName: iconName, variant: variant, image: cgImage, at: tmp)
                }
                return count
            }
            DispatchQueue.main.async {
                self.thumbnailCache.removeAllObjects()
                self.fileThumbnailCache.removeAllObjects()
                completion(result)
            }
        }
    }

    /// Replaces the base (light) icon renditions of the icon asset — every size /
    /// idiom sharing the asset name, without an appearance override. Completion
    /// returns how many renditions were rewritten.
    func replaceBaseIcon(of rendition: Rendition, iconName: String? = nil, in catalog: AssetCatalog, fileURL: URL,
                         with image: UIImage, completion: @escaping (Result<Int, Error>) -> Void) {
        guard let cgImage = image.cgImage else {
            completion(.failure(StringError(L("无法读取所选图片"))))
            return
        }
        queue.async {
            let result = Result { () -> Int in
                var count = 0
                try Self.mutateCopy(of: fileURL) { tmp in
                    count = try catalog.replaceBaseIcon(of: rendition, iconName: iconName, image: cgImage, at: tmp)
                }
                return count
            }
            DispatchQueue.main.async {
                self.thumbnailCache.removeAllObjects()
                self.fileThumbnailCache.removeAllObjects()
                completion(result)
            }
        }
    }

    func remove(_ rendition: Rendition, from catalog: AssetCatalog, fileURL: URL,
                completion: @escaping (Result<Void, Error>) -> Void) {
        queue.async {
            let result = Result {
                try Self.mutateCopy(of: fileURL) { tmp in
                    try catalog.remove(rendition, at: tmp)
                }
            }
            DispatchQueue.main.async {
                self.thumbnailCache.removeAllObjects()
                self.fileThumbnailCache.removeAllObjects()
                completion(result)
            }
        }
    }

    private static func mutateCopy(of fileURL: URL, _ body: (URL) throws -> Void) throws {
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("\(UUID().uuidString).car")
        try FileManager.default.copyItem(at: fileURL, to: tmp)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try body(tmp)

        do {
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: tmp)
        } catch {
            // Some file providers refuse replaceItemAt; fall back to remove + move.
            try? FileManager.default.removeItem(at: fileURL)
            try FileManager.default.moveItem(at: tmp, to: fileURL)
        }
    }

    // MARK: Export

    /// Writes a PNG (or the raw payload) for a rendition into a temp folder, off the main thread.
    func exportFile(for rendition: Rendition, completion: @escaping (URL?) -> Void) {
        queue.async {
            let directory = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("CarEdit-Export", isDirectory: true)
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let baseName = rendition.name.replacingOccurrences(of: "/", with: "_").isEmpty
                ? "rendition"
                : rendition.name.replacingOccurrences(of: "/", with: "_")
            let stamp = UUID().uuidString.prefix(6)
            var output: URL?

            if rendition.type != .color, let image = rendition.image {
                let url = directory.appendingPathComponent("\(baseName)-\(stamp).png")
                if let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) {
                    CGImageDestinationAddImage(destination, image, nil)
                    if CGImageDestinationFinalize(destination) {
                        output = url
                    }
                }
            }

            if output == nil {
                let data: Data? = rendition.rawData
                if let data, !data.isEmpty {
                    let url = directory
                        .appendingPathComponent("\(baseName)-\(stamp)")
                        .appendingPathExtension(rendition.preferredFileExtension)
                    if (try? data.write(to: url)) != nil {
                        output = url
                    }
                }
            }

            DispatchQueue.main.async { completion(output) }
        }
    }

    func extractAll(from catalog: AssetCatalog, completion: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            let result = Result { () -> URL in
                let base = AppPaths.exports
                let folderName = catalog.fileURL.deletingPathExtension().lastPathComponent
                let stamp = Self.folderStamp()
                let destination = base.appendingPathComponent("\(folderName)-\(stamp)")
                try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
                try catalog.extractAll(to: destination)
                return destination
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private static func folderStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }
}
