import Foundation
import UIKit

extension Notification.Name {
    /// Posted on the main thread whenever cached icons are dropped
    /// (list refresh, icon write-back, cache clear) so views showing a
    /// cached icon reload it.
    static let appIconCacheDidChange = Notification.Name("CarEditAppIconCacheDidChange")
}

/// Decodes an installed app's real icon from its own Assets.car for list
/// display. Local only: no App Store lookup (sideloaded apps are not in
/// the store, storefronts differ by region, and the bundle icon is the
/// one actually on the home screen).
///
/// Decoded icons live in two caches:
///   * memory — this launch, per bundle ID;
///   * disk   — Documents/CarEdit/IconCache/<bundle ID>/{light,dark}.png,
///              written right after a decode so the next launch (and any
///              later visit) shows the row without parsing the app's
///              Assets.car again.
///
/// The disk copy is only replaced when the user refreshes: the
/// installed-apps list (rescan → clearAll), one app's .car list
/// (refreshCars → invalidate), an icon is written back / restored
/// (invalidate), or the cache is cleared. Decoding happens off the main
/// thread, one app at a time, on a serial queue.
enum AppIconImageProvider {
    struct Icons {
        var light: UIImage?
        /// Only when the app ships a real dark variant; never the
        /// simulated system-generated preview.
        var dark: UIImage?
    }

    private static let lock = NSLock()
    private static var cache: [String: Icons] = [:]
    /// Serial decode queue. Disk removals are queued here too, so a
    /// clear/invalidate issued before a reload always finishes first.
    private static let queue = DispatchQueue(label: "caredit.icon-decode", qos: .userInitiated)

    static func icons(for app: InstalledApp) async -> Icons {
        lock.lock()
        let hit = cache[app.bundleID]
        lock.unlock()
        if let hit { return hit }
        let icons = await withCheckedContinuation { (continuation: CheckedContinuation<Icons, Never>) in
            queue.async {
                var result: Icons
                if let onDisk = loadFromDisk(bundleID: app.bundleID) {
                    result = onDisk
                } else {
                    var decoded = Icons()
                    if let snapshot = AppIconInspector.inspect(app: app) {
                        decoded.light = snapshot.light.image
                        if snapshot.darkSource == .provided {
                            decoded.dark = snapshot.dark.image
                        }
                    }
                    saveToDisk(decoded, bundleID: app.bundleID)
                    result = decoded
                }
                lock.lock()
                cache[app.bundleID] = result
                lock.unlock()
                continuation.resume(returning: result)
            }
        }
        return icons
    }

    /// After an icon edit or restore, drop the cached decode so the list
    /// shows the new icon. Clears memory and the bundle's disk folder.
    static func invalidate(bundleID: String) {
        lock.lock()
        cache[bundleID] = nil
        lock.unlock()
        let dir = folder(for: bundleID)
        queue.async { try? FileManager.default.removeItem(at: dir) }
        postChange()
    }

    /// Drops every cached decode: the whole memory table and the on-disk
    /// icon cache. Used by the list's rescan (the next row render reads
    /// each icon from its bundle again and rewrites the cache) and by
    /// 「清除缓存」.
    static func clearAll() {
        lock.lock(); cache = [:]; lock.unlock()
        queue.async { try? FileManager.default.removeItem(at: AppPaths.iconCache) }
        postChange()
    }

    // MARK: Disk cache

    private static func folder(for bundleID: String) -> URL {
        let safe = bundleID
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        return AppPaths.iconCache.appendingPathComponent(safe, isDirectory: true)
    }

    /// The folder existing means "already decoded" — even when empty
    /// (apps whose Assets.car has no readable icon are not retried until
    /// the list is refreshed).
    private static func loadFromDisk(bundleID: String) -> Icons? {
        let dir = folder(for: bundleID)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: dir.path, isDirectory: &isDir),
              isDir.boolValue else { return nil }
        var icons = Icons()
        icons.light = UIImage(contentsOfFile: dir.appendingPathComponent("light.png").path)
        icons.dark = UIImage(contentsOfFile: dir.appendingPathComponent("dark.png").path)
        return icons
    }

    private static func saveToDisk(_ icons: Icons, bundleID: String) {
        let dir = folder(for: bundleID)
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let lightURL = dir.appendingPathComponent("light.png")
            let darkURL = dir.appendingPathComponent("dark.png")
            if let data = pngData(icons.light) {
                try data.write(to: lightURL, options: .atomic)
            } else {
                try? fm.removeItem(at: lightURL)
            }
            if let data = pngData(icons.dark) {
                try data.write(to: darkURL, options: .atomic)
            } else {
                try? fm.removeItem(at: darkURL)
            }
        } catch {
            // A failed cache write must never break the list.
        }
    }

    /// The list shows the icon at 46 pt (138 px on @3x), so the cached
    /// copy is capped well below the 240 px preview to keep it small.
    private static func pngData(_ image: UIImage?, maxPixel: CGFloat = 160) -> Data? {
        guard let image else { return nil }
        if let cg = image.cgImage, CGFloat(max(cg.width, cg.height)) > maxPixel,
           let small = CatalogService.downscaled(cg, maxPixel: maxPixel) {
            return small.pngData()
        }
        return image.pngData()
    }

    private static func postChange() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .appIconCacheDidChange, object: nil)
        }
    }
}
