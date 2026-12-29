import Foundation

/// One `.car` file found inside an installed app bundle.
struct AppCarFile: Identifiable, Hashable {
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
        guard !dir.isEmpty else { return "包根目录" }
        // Drop the leading "Name.app/" component.
        if let slash = dir.firstIndex(of: "/") {
            return String(dir[dir.index(after: slash)...])
        }
        return "包根目录"
    }

    var isTopLevel: Bool {
        // "WeChat.app/Assets.car" → dir "WeChat.app" → top level.
        !(relativePath as NSString).deletingLastPathComponent.contains("/")
    }
}

/// An app under /var/containers/Bundle/Application with the `.car` files it ships.
struct InstalledApp: Identifiable, Hashable {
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
            result.unreadableReason = "无法读取 App 安装目录：\(error.localizedDescription)"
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

    /// Re-lists the `.car` files of one app (after the engine is ready).
    static func cars(in bundleURL: URL) -> [AppCarFile] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: bundleURL,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let prefix = bundleURL.deletingLastPathComponent().path + "/"
        var cars: [AppCarFile] = []
        for case let url as URL in enumerator {
            guard url.pathExtension.lowercased() == "car" else { continue }
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey])
            guard values?.isRegularFile != false else { continue }
            var relative = url.path
            if relative.hasPrefix(prefix) { relative.removeFirst(prefix.count) }
            cars.append(AppCarFile(
                url: url,
                relativePath: relative,
                size: Int64(values?.fileSize ?? 0),
                modified: values?.contentModificationDate ?? .distantPast
            ))
        }
        // Assets.car at the bundle root first, then by path.
        return cars.sorted { lhs, rhs in
            if lhs.isTopLevel != rhs.isTopLevel { return lhs.isTopLevel }
            return lhs.relativePath.localizedStandardCompare(rhs.relativePath) == .orderedAscending
        }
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
