import Foundation
import UIKit
import AssetCatalogKit

/// Which home-screen icon slot the user tapped.
enum AppIconSlot: String {
    case light
    case dark

    var title: String { self == .light ? "亮色图标" : "深色图标" }
}

/// Snapshot of an app's icon as it currently looks in its bundle.
struct AppIconSnapshot {
    struct Slot {
        var image: UIImage?
        var renditionName: String?
        var sizeText: String

        var exists: Bool { renditionName != nil }
    }

    var iconName: String
    var carRelativePath: String
    var light: Slot
    var dark: Slot
    /// Loose icon PNGs in the bundle root (CFBundleIconFiles). Some apps
    /// ship these next to Assets.car; if the system prefers them, editing
    /// only the .car will not change the home-screen icon.
    var looseIconFiles: [String] = []
}

/// Finds the home-screen icon (light + dark) of an installed app inside its
/// `.car` files, and the renditions an edit should act on.
enum AppIconInspector {
    /// CFBundleIcons → CFBundlePrimaryIcon → CFBundleIconName, or "AppIcon".
    static func iconName(inBundle bundleURL: URL) -> String {
        let plistURL = bundleURL.appendingPathComponent("Info.plist")
        if let info = NSDictionary(contentsOf: plistURL) as? [String: Any] {
            if let icons = info["CFBundleIcons"] as? [String: Any],
               let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
               let name = primary["CFBundleIconName"] as? String, !name.isEmpty {
                return name
            }
            if let name = info["CFBundleIconName"] as? String, !name.isEmpty {
                return name
            }
        }
        return "AppIcon"
    }

    /// The renditions an icon edit acts on: the largest light ("亮色") icon and,
    /// when the catalog has one, the largest dark ("深色") variant.
    struct Targets {
        let assetName: String
        let light: Rendition
        let dark: Rendition?
    }

    static func targets(in catalog: AssetCatalog, iconName: String) -> Targets? {
        let icons = catalog.allRenditions.filter { $0.type == .icon }
        guard !icons.isEmpty else { return nil }

        // part 220 entries carry the real pixels; 218 entries are placeholders.
        let pixelIcons = icons.filter { $0.part == 220 }
        let pool = pixelIcons.isEmpty ? icons : pixelIcons

        // Sizes may be stored as "AppIcon60x60" etc. under a CFBundleIconName
        // of "AppIcon"; match the whole family, not just the exact name.
        var candidates = pool.filter {
            $0.assetName == iconName
                || AssetCatalog.hasFamilyPrefix($0.assetName, base: iconName)
                || AssetCatalog.hasFamilyPrefix($0.name, base: iconName)
        }
        if candidates.isEmpty {
            candidates = pool.filter { $0.assetName.localizedCaseInsensitiveContains("AppIcon") }
        }
        if candidates.isEmpty { candidates = pool }
        guard !candidates.isEmpty else { return nil }

        let registry = catalog.registeredAppearances
        let darkID = Int(registry["UIAppearanceDark"] ?? 1)
        let tintedID = registry["ISAppearanceTintable"].map { Int($0) } ?? -1

        let baseOnes = candidates.filter { $0.appearanceID != darkID && $0.appearanceID != tintedID }
        guard let light = largest(baseOnes.isEmpty ? candidates : baseOnes) else { return nil }
        let dark = largest(candidates.filter { $0.appearanceID == darkID })
        return Targets(assetName: light.assetName, light: light, dark: dark)
    }

    /// Scans the app's `.car` files (top-level first) for the icon. When a
    /// library copy exists (`libraryURLForCar`), that copy is read instead so the
    /// card shows the edited icon.
    static func inspect(app: InstalledApp,
                        libraryURLForCar: ((String) -> URL?)? = nil) -> AppIconSnapshot? {
        let name = iconName(inBundle: app.bundleURL)
        for car in app.cars {
            let readURL = libraryURLForCar?(car.url.path) ?? car.url
            guard let catalog = try? AssetCatalog(fileURL: readURL) else { continue }
            if var snapshot = snapshot(in: catalog, car: car, iconName: name) {
                snapshot.looseIconFiles = looseIconFiles(inBundle: app.bundleURL, iconName: name)
                return snapshot
            }
        }
        return nil
    }

    private static func snapshot(in catalog: AssetCatalog, car: AppCarFile, iconName: String) -> AppIconSnapshot? {
        guard let targets = targets(in: catalog, iconName: iconName) else { return nil }
        let lightImage = preview(targets.light)
        let darkImage = targets.dark.flatMap { preview($0) }
        return AppIconSnapshot(
            iconName: targets.assetName,
            carRelativePath: car.relativePath,
            light: AppIconSnapshot.Slot(
                image: lightImage,
                renditionName: targets.light.name,
                sizeText: sizeText(targets.light)
            ),
            dark: AppIconSnapshot.Slot(
                image: darkImage,
                renditionName: targets.dark?.name,
                sizeText: targets.dark.map(sizeText) ?? "无深色图标"
            )
        )
    }

    private static func largest(_ list: [Rendition]) -> Rendition? {
        list.max { lhs, rhs in
            lhs.pixelSize.width * lhs.pixelSize.height < rhs.pixelSize.width * rhs.pixelSize.height
        }
    }


    /// Icon PNGs sitting loose in the bundle root, e.g. "AppIcon60x60@3x.png".
    static func looseIconFiles(inBundle bundleURL: URL, iconName: String) -> [String] {
        let fm = FileManager.default
        var names = Set<String>()
        let plistURL = bundleURL.appendingPathComponent("Info.plist")
        if let info = NSDictionary(contentsOf: plistURL) as? [String: Any],
           let icons = info["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let files = primary["CFBundleIconFiles"] as? [String] {
            for file in files {
                for candidate in [file, file + ".png"] {
                    if fm.fileExists(atPath: bundleURL.appendingPathComponent(candidate).path) {
                        names.insert(candidate)
                    }
                }
            }
        }
        let contents = (try? fm.contentsOfDirectory(atPath: bundleURL.path)) ?? []
        for name in contents
        where name.hasPrefix(iconName) && name.lowercased().hasSuffix(".png") {
            names.insert(name)
        }
        return names.sorted()
    }

    static func preview(_ rendition: Rendition, maxPixel: CGFloat = 240) -> UIImage? {
        guard let cg = rendition.image else { return nil }
        return CatalogService.downscaled(cg, maxPixel: maxPixel)
    }

    static func sizeText(_ rendition: Rendition) -> String {
        "\(Int(rendition.pixelSize.width.rounded())) × \(Int(rendition.pixelSize.height.rounded()))"
    }
}
