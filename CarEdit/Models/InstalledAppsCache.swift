import Foundation
import Combine

/// Cache of the installed-apps scan, persisted across launches.
///
/// The directory is scanned only once ever (the first time the engine is
/// ready and no cache file exists). After that the cached list is loaded
/// from disk on launch and shown as-is: entering or leaving the
/// installed-apps pages, or relaunching CarEdit, never rescans. Only an
/// explicit user action (「重新扫描」/ pull to refresh / an app page's
/// refresh button) updates the cache.
@MainActor
final class InstalledAppsCache: ObservableObject {
    static let shared = InstalledAppsCache()

    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var scanError: String?
    @Published private(set) var isScanning = false
    /// True once a scan has completed at least once (this launch or a
    /// previous one, via the persisted cache).
    @Published private(set) var hasScanned = false
    @Published private(set) var lastScanAt: Date?
    /// Incremented per scan; stale results (watchdog-restarted scans)
    /// are dropped instead of overwriting newer state.
    private var scanGeneration = 0

    private struct Persisted: Codable {
        var apps: [InstalledApp]
        var lastScanAt: Date
    }

    private static var cacheURL: URL {
        let base = FileManager.default.urls(
            for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("installed-apps-cache.json")
    }

    private init() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let persisted = try? JSONDecoder().decode(Persisted.self, from: data) {
            apps = persisted.apps
            lastScanAt = persisted.lastScanAt
            hasScanned = true
        }
    }

    private func persist() {
        guard let lastScanAt else { return }
        let persisted = Persisted(apps: apps, lastScanAt: lastScanAt)
        guard let data = try? JSONEncoder().encode(persisted) else { return }
        try? FileManager.default.createDirectory(
            at: Self.cacheURL.deletingLastPathComponent(),
            withIntermediateDirectories: true)
        try? data.write(to: Self.cacheURL, options: .atomic)
    }

    /// Very first scan only (no persisted cache yet); later calls are
    /// no-ops, including after relaunch.
    /// Drops the persisted scan cache; the next visit to the
    /// installed-apps page scans once again.
    func clear() {
        scanGeneration += 1
        isScanning = false
        apps = []
        scanError = nil
        hasScanned = false
        lastScanAt = nil
        try? FileManager.default.removeItem(at: Self.cacheURL)
    }

    func scanIfNeeded() {
        guard !hasScanned else { return }
        rescan()
    }

    /// Explicit user-requested refresh. Always runs: if a previous
    /// scan is stuck (directory read blocked), this supersedes it —
    /// the old result is discarded by generation check. Previously a
    /// stuck isScanning made every later tap a silent no-op.
    func rescan() {
        scanGeneration += 1
        let generation = scanGeneration
        isScanning = true
        scanError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = InstalledAppsScanner.scan()
            Task { @MainActor in
                guard generation == self.scanGeneration else { return }
                // Keep the previous list if a manual rescan fails to
                // read the directory (e.g. engine not ready), rather
                // than blanking the page.
                if result.unreadableReason == nil || self.apps.isEmpty {
                    self.apps = result.apps
                }
                self.scanError = result.unreadableReason
                self.isScanning = false
                self.hasScanned = true
                if result.unreadableReason == nil {
                    self.lastScanAt = Date()
                    self.persist()
                    // The user asked for a fresh list: drop the decoded
                    // icon cache (memory + disk) so every row reads its
                    // icon from the bundle again and rewrites the cache.
                    AppIconImageProvider.clearAll()
                }
            }
        }
    }

    /// Re-lists one app's `Assets.car` and updates the cache in place.
    /// Used by the manual refresh button on an app's page; never called
    /// just because a page appeared.
    func refreshCars(for app: InstalledApp, completion: @escaping ([AppCarFile]) -> Void) {
        let bundleURL = app.bundleURL
        DispatchQueue.global(qos: .userInitiated).async {
            let fresh = InstalledAppsScanner.cars(in: bundleURL)
            Task { @MainActor in
                if let index = self.apps.firstIndex(where: { $0.id == app.id }) {
                    let old = self.apps[index]
                    self.apps[index] = InstalledApp(
                        id: old.id, name: old.name, bundleID: old.bundleID,
                        version: old.version, build: old.build,
                        bundleURL: old.bundleURL, cars: fresh
                    )
                    self.persist()
                }
                // A refreshed .car list also refreshes this app's icon.
                AppIconImageProvider.invalidate(bundleID: app.bundleID)
                completion(fresh)
            }
        }
    }
}
