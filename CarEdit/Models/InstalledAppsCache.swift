import Foundation
import Combine

/// Cache of the installed-apps scan for this launch.
///
/// Scanning walks every app bundle under
/// /var/containers/Bundle/Application, which is slow enough to be
/// noticeable. It therefore runs once — the first time the engine is
/// ready — and afterwards only when the user explicitly asks
/// (「重新扫描」/ pull to refresh). Entering or leaving the installed-apps
/// pages never rescans on its own.
@MainActor
final class InstalledAppsCache: ObservableObject {
    static let shared = InstalledAppsCache()

    @Published private(set) var apps: [InstalledApp] = []
    @Published private(set) var scanError: String?
    @Published private(set) var isScanning = false
    /// True after the first scan of this launch has finished (even an
    /// empty or failed one, so a failure is not retried on every entry).
    @Published private(set) var hasScanned = false
    @Published private(set) var lastScanAt: Date?

    private init() {}

    /// First scan of this launch only; later calls are no-ops.
    func scanIfNeeded() {
        guard !hasScanned else { return }
        rescan()
    }

    /// Explicit user-requested refresh.
    func rescan() {
        guard !isScanning else { return }
        isScanning = true
        scanError = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let result = InstalledAppsScanner.scan()
            Task { @MainActor in
                self.apps = result.apps
                self.scanError = result.unreadableReason
                self.isScanning = false
                self.hasScanned = true
                self.lastScanAt = Date()
            }
        }
    }

    /// Re-lists one app's `.car` files and updates the cache in place.
    /// Used by the manual refresh button on an app's page; never called
    /// just because a page appeared.
    func refreshCars(for app: InstalledApp, completion: @escaping ([AppCarFile]) -> Void) {
        let bundleURL = app.bundleURL
        DispatchQueue.global(qos: .userInitiated).async {
            let fresh = InstalledAppsScanner.cars(in: bundleURL)
            Task { @MainActor in
                if !fresh.isEmpty,
                   let index = self.apps.firstIndex(where: { $0.id == app.id }) {
                    let old = self.apps[index]
                    self.apps[index] = InstalledApp(
                        id: old.id, name: old.name, bundleID: old.bundleID,
                        version: old.version, build: old.build,
                        bundleURL: old.bundleURL, cars: fresh
                    )
                }
                completion(fresh)
            }
        }
    }
}
