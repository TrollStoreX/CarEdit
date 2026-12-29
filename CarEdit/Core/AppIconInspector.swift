import Foundation
import UIKit
import AssetCatalogKit

/// Which home-screen icon slot the user tapped.
enum AppIconSlot: String {
    case light
    case dark

    var title: String { self == .light ? "浅色图标" : "深色图标" }
}

/// Snapshot of an app's icon as it currently looks in its bundle.
struct AppIconSnapshot {
    struct Slot {
        var image: UIImage?
        var renditionName: String?
        var sizeText: String

        var exists: Bool { renditionName != nil }
    }

    /// Where the dark home-screen icon comes from.
    enum DarkSource {
        /// The developer shipped a UIAppearanceDark variant in the .car.
        case provided
        /// No dark variant in the .car: iOS generates the dark icon from
        /// the light one at runtime (IconServices). There is no dark
        /// image stored in the bundle to read or edit; writing a custom
        /// dark variant overrides the system-generated one, and restoring
        /// the original .car returns to system generation.
        case systemGenerated
    }

    var iconName: String
    var carRelativePath: String
    var light: Slot
    var dark: Slot
    var darkSource: DarkSource = .systemGenerated
    /// iOS 26 layered (Liquid Glass) icon stack present in the .car.
    /// Editing flattens it so the system uses the flat icon.
    var hasLayeredIcon: Bool = false
    /// Loose icon PNGs in the bundle root (CFBundleIconFiles). Some apps
    /// ship these next to Assets.car; if the system prefers them, editing
    /// only the .car will not change the home-screen icon.
    var looseIconFiles: [String] = []
    /// Facet-style preflight counts over every icon rendition (part 220)
    /// in the car, shown before editing so un-replaceable or fallback
    /// cases are visible up front instead of after a respring.
    var iconRenditionCount: Int = 0
    var darkRenditionCount: Int = 0
    var tintedRenditionCount: Int = 0
    /// Icon renditions outside the primary family (alternate icons etc.).
    var alternateRenditionCount: Int = 0
    /// Non-dark icon renditions carrying real pixels (replaceable).
    var pixelIconCount: Int = 0
    /// Icon renditions that are internal links to a shared canvas.
    var internalLinkIconCount: Int = 0
    /// Icon renditions belonging to the primary icon family.
    var familyIconCount: Int = 0
    /// Info.plist declares CFBundleIconName (primary icon). Without it
    /// the system may ignore appearance variants in the .car.
    var infoDeclaresIconName: Bool = true
}

/// Finds the home-screen icon (light + dark) of an installed app inside its
/// `.car` files, and the renditions an edit should act on.
enum AppIconInspector {
    /// CFBundleIcons → CFBundlePrimaryIcon → CFBundleIconName, or "AppIcon".
    static func infoDeclaresIconName(inBundle bundleURL: URL) -> Bool {
        let plistURL = bundleURL.appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: plistURL) as? [String: Any] else { return false }
        if let icons = info["CFBundleIcons"] as? [String: Any],
           let primary = icons["CFBundlePrimaryIcon"] as? [String: Any],
           let name = primary["CFBundleIconName"] as? String, !name.isEmpty {
            return true
        }
        if let name = info["CFBundleIconName"] as? String, !name.isEmpty { return true }
        return false
    }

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
        /// True only when the catalog actually registers UIAppearanceDark
        /// and the icon family carries a rendition for it.
        let darkProvided: Bool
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

        // Recognition of a developer-provided dark icon needs both:
        // 1. APPEARANCEKEYS registers "UIAppearanceDark" -> numeric id
        //    (actool only writes the row when a dark variant exists), and
        // 2. the icon family has a rendition whose appearance slot is
        //    that id. Missing either means iOS generates the dark icon
        //    from the light one at runtime; nothing dark is in the .car.
        //    (The tinted icon works the same way via ISAppearanceTintable.)
        let registry = catalog.registeredAppearances
        let registeredDarkID = registry["UIAppearanceDark"].map { Int($0) }
        let tintedID = registry["ISAppearanceTintable"].map { Int($0) } ?? -1
        // Legacy fallback: if the registry cannot be read at all, an
        // appearance-1 rendition is still almost certainly the dark one.
        let darkID = registeredDarkID ?? 1

        let baseOnes = candidates.filter { $0.appearanceID != darkID && $0.appearanceID != tintedID }
        guard let light = largest(baseOnes.isEmpty ? candidates : baseOnes) else { return nil }
        let darkCandidate = largest(candidates.filter { $0.appearanceID == darkID })
        let darkProvided = darkCandidate != nil
            && (registeredDarkID != nil || registry.isEmpty)
        return Targets(assetName: light.assetName, light: light,
                       dark: darkProvided ? darkCandidate : nil,
                       darkProvided: darkProvided)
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
                snapshot.infoDeclaresIconName = infoDeclaresIconName(inBundle: app.bundleURL)
                return snapshot
            }
        }
        return nil
    }

    private static func snapshot(in catalog: AssetCatalog, car: AppCarFile, iconName: String) -> AppIconSnapshot? {
        guard let targets = targets(in: catalog, iconName: iconName) else { return nil }
        let lightImage = preview(targets.light)
        // System-generated dark: no image exists in the bundle, so show a
        // simulated preview (approximation of the system darkening),
        // clearly labelled as such in the card.
        let darkImage: UIImage?
        if let dark = targets.dark {
            darkImage = preview(dark)
        } else if let lightCG = targets.light.image,
                  let simulated = AppearanceImageFactory.autoDark(from: lightCG) {
            darkImage = CatalogService.downscaled(simulated, maxPixel: 240)
        } else {
            darkImage = nil
        }
        let registry = catalog.registeredAppearances
        let darkID = registry["UIAppearanceDark"].map { Int($0) } ?? (registry.isEmpty ? 2 : -1)
        let tintedID = registry["ISAppearanceTintable"].map { Int($0) } ?? -1
        let allIcons = catalog.allRenditions.filter { $0.type == .icon && $0.part == 220 }
        var result = AppIconSnapshot(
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
                sizeText: targets.dark.map(sizeText) ?? "系统生成"
            ),
            darkSource: targets.darkProvided ? .provided : .systemGenerated,
            hasLayeredIcon: catalog.hasLayeredIcon(iconName: iconName)
        )
        result.iconRenditionCount = allIcons.count
        result.darkRenditionCount = allIcons.filter { $0.appearanceID == darkID }.count
        result.tintedRenditionCount = allIcons.filter { $0.appearanceID == tintedID }.count
        result.alternateRenditionCount = allIcons.filter {
            !AssetCatalog.isIconFamily($0, of: targets.light, iconName: iconName)
        }.count
        result.pixelIconCount = allIcons.filter {
            $0.appearanceID != darkID && !$0.isInternalLink
        }.count
        result.internalLinkIconCount = allIcons.filter { $0.isInternalLink }.count
        result.familyIconCount = allIcons.filter {
            AssetCatalog.isIconFamily($0, of: targets.light, iconName: iconName)
        }.count
        return result
    }

    private static func largest(_ list: [Rendition]) -> Rendition? {
        list.max { lhs, rhs in
            lhs.pixelSize.width * lhs.pixelSize.height < rhs.pixelSize.width * rhs.pixelSize.height
        }
    }


    /// Icon PNGs sitting loose in the bundle root, e.g. "AppIcon60x60@3x.png".
    /// Mean absolute pixel difference (0...1) between two icon images,
    /// downscaled to 32x32. Used after write-back to verify the bundle
    /// really carries the new icon: near 0 = same image.
    static func iconDifference(_ a: UIImage, _ b: UIImage) -> Double? {
        func pixels(_ image: UIImage) -> [UInt8]? {
            let size = 32
            var buffer = [UInt8](repeating: 0, count: size * size * 4)
            guard let ctx = CGContext(data: &buffer, width: size, height: size,
                                      bitsPerComponent: 8, bytesPerRow: size * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                  let cg = image.cgImage else { return nil }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: size, height: size))
            return buffer
        }
        guard let pa = pixels(a), let pb = pixels(b), pa.count == pb.count else { return nil }
        var total = 0.0
        for i in pa.indices { total += Double(abs(Int(pa[i]) - Int(pb[i]))) }
        return total / Double(pa.count) / 255.0
    }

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
