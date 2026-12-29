import Foundation
import UIKit

/// Decodes an installed app's real icon from its own Assets.car for list
/// display. Local only: no App Store lookup (sideloaded apps are not in
/// the store, storefronts differ by region, and the bundle icon is the
/// one actually on the home screen). Results are cached per bundle ID;
/// loading happens off the main thread, one app at a time.
enum AppIconImageProvider {
    struct Icons {
        var light: UIImage?
        /// Only when the app ships a real dark variant; never the
        /// simulated system-generated preview.
        var dark: UIImage?
    }

    private static let lock = NSLock()
    private static var cache: [String: Icons] = [:]
    private static let queue = DispatchQueue(label: "caredit.icon-decode", qos: .userInitiated)

    static func icons(for app: InstalledApp) async -> Icons {
        lock.lock()
        let hit = cache[app.bundleID]
        lock.unlock()
        if let hit { return hit }
        let icons = await withCheckedContinuation { (continuation: CheckedContinuation<Icons, Never>) in
            queue.async {
                var result = Icons()
                if let snapshot = AppIconInspector.inspect(app: app) {
                    result.light = snapshot.light.image
                    if snapshot.darkSource == .provided {
                        result.dark = snapshot.dark.image
                    }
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
    /// shows the new icon.
    static func clearAll() {
        lock.lock(); cache = [:]; lock.unlock()
    }

    static func invalidate(bundleID: String) {
        lock.lock()
        cache[bundleID] = nil
        lock.unlock()
    }
}
