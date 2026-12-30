import Foundation

/// One `.car` file found inside an installed app bundle.
struct AppCarFile: Identifiable, Hashable, Codable {
    let url: URL
    /// Path relative to the bundle's container folder, e.g. "WeChat.app/Assets.car".
    let relativePath: String
    let size: Int64
    let modified: Date

    var id: String { url.path }
    var name: String { url.lastPathComponent }

    /// Folder of the file inside the `.app`, e.g. "PlugIns/Share.appex".
    var location: String {
        let dir = (relativePath as NSString).deletingLastPathComponent
        guard !dir.isEmpty else { return L("包根目录") }
        // Drop the leading "Name.app/" component.
        if let slash = dir.firstIndex(of: "/") {
            return String(dir[dir.index(after: slash)...])
        }
        return L("包根目录")
    }

    var isTopLevel: Bool {
        // "WeChat.app/Assets.car" → dir "WeChat.app" → top level.
        !(relativePath as NSString).deletingLastPathComponent.contains("/")
    }
}

/// An app under /var/containers/Bundle/Application with the `.car` files it ships.
struct InstalledApp: Identifiable, Hashable, Codable {
    let id: String
    let name: String
    let bundleID: String
    let version: String
    let build: String
    let bundleURL: URL
    let cars: [AppCarFile]

    var totalCarSize: Int64 { cars.reduce(0) { $0 + $1.size } }
}

enum InstalledAppsScanner {
    static let applicationsRoot = URL(fileURLWithPath: "/var/containers/Bundle/Application", isDirectory: true)

    struct ScanResult {
        var apps: [InstalledApp] = []
        var unreadableReason: String?
    }

    /// Walks /var/containers/Bundle/Application. Call on a background queue:
    /// large bundles (WeChat ships thousands of files) take a moment.
    static func scan() -> ScanResult {
        var result = ScanResult()
        let fm = FileManager.default
        let containers: [URL]
        do {
            containers = try fm.contentsOfDirectory(
                at: applicationsRoot,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )
        } catch {
            result.unreadableReason = String(format: L("无法读取 App 安装目录：%@"), "\(error.localizedDescription)")
            return result
        }

        for container in containers {
            guard (try? container.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let bundles = (try? fm.contentsOfDirectory(
                at: container,
                includingPropertiesForKeys: [.isDirectoryKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            for bundle in bundles where bundle.pathExtension.lowercased() == "app" {
                if let app = inspect(bundleURL: bundle) {
                    result.apps.append(app)
                }
            }
        }

        result.apps.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return result
    }

    /// Library file name for a `.car` copied out of an app: "微信-Assets.car",
    /// or "微信-Share.appex-Assets.car" for nested bundles.
    static func libraryFileName(for app: InstalledApp, car: AppCarFile) -> String {
        var parts: [String] = [app.name]
        if !car.isTopLevel, let folder = car.location.split(separator: "/").last {
            parts.append(String(folder))
        }
        parts.append(car.name)
        return parts.joined(separator: "-")
            .replacingOccurrences(of: ":", with: "-")
            .replacingOccurrences(of: "\\", with: "-")
    }

    /// Only the bundle-root `Assets.car` is listed. Nested `.car` files
    /// (frameworks, extensions, other names) are intentionally not
    /// shown, which also makes scanning much faster than walking every
    /// bundle recursively.
    static func cars(in bundleURL: URL) -> [AppCarFile] {
        let url = bundleURL.appendingPathComponent("Assets.car")
        let values = try? url.resourceValues(
            forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
        guard values?.isRegularFile == true else { return [] }
        return [AppCarFile(
            url: url,
            relativePath: bundleURL.lastPathComponent + "/Assets.car",
            size: Int64(values?.fileSize ?? 0),
            modified: values?.contentModificationDate ?? .distantPast
        )]
    }

    private static func inspect(bundleURL: URL) -> InstalledApp? {
        let plistURL = bundleURL.appendingPathComponent("Info.plist")
        guard let info = NSDictionary(contentsOf: plistURL) as? [String: Any] else { return nil }

        let bundleID = info["CFBundleIdentifier"] as? String ?? ""
        let displayName = (info["CFBundleDisplayName"] as? String)
            ?? (info["CFBundleName"] as? String)
            ?? bundleURL.deletingPathExtension().lastPathComponent
        let version = info["CFBundleShortVersionString"] as? String ?? ""
        let build = (info["CFBundleVersion"] as? String) ?? ""

        let cars = cars(in: bundleURL)
        // Apps without any .car have nothing to offer here.
        guard !cars.isEmpty else { return nil }

        return InstalledApp(
            id: bundleURL.path,
            name: displayName,
            bundleID: bundleID,
            version: version,
            build: build,
            bundleURL: bundleURL,
            cars: cars
        )
    }
}
