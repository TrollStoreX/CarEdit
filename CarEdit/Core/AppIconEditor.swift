import Foundation
import UIKit
import AssetCatalogKit

/// Applies an icon change to the **library copy** of an app's `.car`
/// (copied out of the app bundle on first use). Writing the result back into
/// the app bundle is `AppBundleWriter`'s job.
enum AppIconEditor {
    struct ApplyResult {
        let document: CarDocument
        let written: Int
        let slot: AppIconSlot
        let copiedFresh: Bool
    }

    /// Writes `image` into the app icon's `slot` (亮色 replaces the base icon
    /// renditions, 深色 adds/overwrites the dark appearance variant).
    /// Completion is delivered on the main queue.
    static func apply(app: InstalledApp, car: AppCarFile, iconName: String,
                      slot: AppIconSlot, image: UIImage,
                      completion: @escaping (Result<ApplyResult, Error>) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let preferred = InstalledAppsScanner.libraryFileName(for: app, car: car)
            let existing = AppPaths.library.appendingPathComponent(preferred)
            let libraryURL: URL
            let copiedFresh: Bool
            do {
                if FileManager.default.fileExists(atPath: existing.path) {
                    libraryURL = existing
                    copiedFresh = false
                } else {
                    libraryURL = try LibraryStore.copyCarFromApp(car.url, preferredName: preferred)
                    copiedFresh = true
                }
            } catch {
                DispatchQueue.main.async { completion(.failure(error)) }
                return
            }

            DispatchQueue.main.async {
                let library = LibraryStore.shared
                guard let doc = library.registerImportedFile(at: libraryURL) else {
                    completion(.failure(StringError("无法在资料库里登记这份副本")))
                    return
                }
                if library.origin(for: doc) == nil {
                    library.setOrigin(AppCarOrigin(
                        appName: app.name, bundleID: app.bundleID,
                        bundlePath: app.bundleURL.path, carPath: car.url.path,
                        importedAt: Date(), lastWrittenAt: nil
                    ), for: libraryURL)
                }

                CatalogService.shared.load(libraryURL) { loadResult in
                    switch loadResult {
                    case .failure(let error):
                        completion(.failure(error))
                    case .success(let catalog):
                        guard let targets = AppIconInspector.targets(in: catalog, iconName: iconName) else {
                            completion(.failure(StringError("这份 .car 里找不到图标资源")))
                            return
                        }
                        let done: (Result<Int, Error>) -> Void = { result in
                            switch result {
                            case .success(let count):
                                completion(.success(ApplyResult(document: doc, written: count,
                                                                slot: slot, copiedFresh: copiedFresh)))
                            case .failure(let error):
                                completion(.failure(error))
                            }
                        }
                        switch slot {
                        case .dark:
                            CatalogService.shared.addAppearanceVariantToAsset(
                                of: targets.light, variant: .dark, in: catalog,
                                fileURL: libraryURL, with: image, completion: done
                            )
                        case .light:
                            CatalogService.shared.replaceBaseIcon(
                                of: targets.light, in: catalog,
                                fileURL: libraryURL, with: image, completion: done
                            )
                        }
                    }
                }
            }
        }
    }
}
