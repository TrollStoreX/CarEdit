import Foundation
import Darwin

/// Asks iconservicesagent to drop a bundle's rendered-icon cache so the
/// home screen re-renders from the modified bundle instead of showing
/// the cached old icon until a reboot. Best effort: private IconServices
/// entry points, looked up at runtime; failure just means the user may
/// need to respring/reboot to see the change.
enum IconCache {
    static func invalidate(bundleID: String) {
        guard !bundleID.isEmpty else { return }
        let path = "/System/Library/PrivateFrameworks/IconServices.framework/IconServices"
        guard let handle = dlopen(path, RTLD_NOW) else { return }
        // Intentionally not dlclose'd: IconServices is a resident framework.

        // Facet calls both, always: the per-bundle invalidation and the
        // all-entries invalidation. Bundle-only left cached renders that
        // came back after respring.
        typealias InvalidateBundle = @convention(c) (CFString) -> Void
        for symbol in ["_ISInvalidateCacheEntriesForBundleIdentifier",
                       "ISInvalidateCacheEntriesForBundleIdentifier"] {
            if let sym = dlsym(handle, symbol) {
                let fn = unsafeBitCast(sym, to: InvalidateBundle.self)
                fn(bundleID as CFString)
                break
            }
        }
        typealias InvalidateAll = @convention(c) () -> Void
        for symbol in ["_ISInvalidateCacheEntries", "ISInvalidateCacheEntries"] {
            if let sym = dlsym(handle, symbol) {
                let fn = unsafeBitCast(sym, to: InvalidateAll.self)
                fn()
                break
            }
        }
    }
}
