import Foundation
import UIKit

/// Where a library `.car` came from when it was copied out of an installed app.
/// Keyed in `LibraryStore.appOrigins` by the library file name.
struct AppCarOrigin: Codable, Hashable {
    var appName: String
    var bundleID: String
    var bundlePath: String
    /// Absolute path of the original `.car` inside the app bundle.
    var carPath: String
    var importedAt: Date
    var lastWrittenAt: Date?
}

/// Library of imported `.car` files, kept inside the app container.
///
/// Deliberately not `@MainActor`: the document picker / app delegate touch it from
/// several system callbacks, and every mutation here is a quick file operation that
/// we run on the main thread.
final class LibraryStore: ObservableObject {
    static let shared = LibraryStore()

    @Published private(set) var documents: [CarDocument] = []
    @Published private(set) var thumbnails: [String: UIImage] = [:]
    @Published var lastError: String?
    @Published var inboxNotice: String?
    @Published private(set) var lastOpenURLDescription: String
    /// App-bundle origin of library files that were copied from an installed app.
    @Published private(set) var appOrigins: [String: AppCarOrigin] = [:]

    private static let lastOpenURLKey = "CarEditLastOpenURL"
    private static let originsFileName = "CarEdit App Origins.json"

    private var originsURL: URL { AppPaths.root.appendingPathComponent(Self.originsFileName) }

    init() {
        lastOpenURLDescription = UserDefaults.standard.string(forKey: Self.lastOpenURLKey) ?? L("尚未收到")
        AppPaths.createDirectoriesIfNeeded()
        loadOrigins()
        importPendingFilesIfNeeded()
        refresh()
    }

    static var libraryDirectory: URL { AppPaths.library }

    // MARK: Listing

    func refresh() {
        AppPaths.createDirectoriesIfNeeded()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: AppPaths.library,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let docs = urls
            .filter { $0.pathExtension.lowercased() == "car" }
            .map(CarDocument.make(url:))
            .sorted { $0.modified > $1.modified }

        documents = docs
        loadMissingThumbnails()
    }

    private func loadMissingThumbnails() {
        for doc in documents where thumbnails[doc.id] == nil {
            loadThumbnail(for: doc)
        }
    }

    func loadThumbnail(for doc: CarDocument) {
        CatalogService.shared.fileThumbnail(for: doc.url) { [weak self] image in
            guard let self, let image else { return }
            self.thumbnails[doc.id] = image
        }
    }

    // MARK: Import

    /// Copies `.car` files into the library. Returns how many were imported.
    /// Sources handed to us by the document picker are temporary copies, while files
    /// dropped into `Documents/Inbox` are removed once they are safely copied.
    @discardableResult
    func importFiles(at urls: [URL]) -> Int {
        AppPaths.createDirectoriesIfNeeded()
        var imported = 0
        var failure: String?

        for url in urls {
            guard url.pathExtension.lowercased() == "car" else { continue }
            let didStart = url.startAccessingSecurityScopedResource()
            let destination = Self.uniqueDestination(for: url.lastPathComponent, in: AppPaths.library)
            let copied: Bool
            do {
                try FileManager.default.copyItem(at: url, to: destination)
                copied = true
            } catch {
                // Security-scoped URLs handed over by another app often refuse a plain
                // copy; going through NSFileCoordinator is the documented way to read them.
                if Self.copyUsingCoordinator(from: url, to: destination) {
                    copied = true
                } else {
                    copied = false
                    failure = error.localizedDescription
                }
            }
            if didStart { url.stopAccessingSecurityScopedResource() }

            if copied {
                imported += 1
                // Clean the inbox copy / temporary picker copy, never the library file.
                let path = url.standardizedFileURL.path
                let libraryPath = AppPaths.library.standardizedFileURL.path
                let documentsPath = AppPaths.documents.standardizedFileURL.path
                if path.hasPrefix(documentsPath), !path.hasPrefix(libraryPath) {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }

        if let failure, imported == 0 {
            lastError = String(format: L("导入失败：%@"), "\(failure)")
        }
        if imported > 0 { refresh() }
        return imported
    }

    /// Picks up `.car` files that arrived from outside the library:
    /// - Documents/Inbox, where iOS drops files handed over by other apps
    /// - Documents itself, where the user can drag files through the Files app
    func importPendingFilesIfNeeded() {
        var candidates: [URL] = []
        for directory in [AppPaths.inbox, AppPaths.documents] {
            guard let contents = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            candidates += contents.filter { $0.pathExtension.lowercased() == "car" }
        }

        guard !candidates.isEmpty else { return }
        let imported = importFiles(at: candidates)
        if imported > 0 {
            inboxNotice = String(format: L("已导入 %@ 个 .car"), "\(imported)")
        }
    }

    /// Called by the app delegate *and* SwiftUI's onOpenURL when another app hands us
    /// a document. Both may fire for the same URL; the short-lived set below keeps the
    /// file from being imported twice.
    func receive(_ url: URL) {
        let stamp = Self.timestamp()
        let description = "\(stamp) · \(url.lastPathComponent)"
        UserDefaults.standard.set(description, forKey: Self.lastOpenURLKey)
        lastOpenURLDescription = description

        let key = url.standardizedFileURL.path
        if recentlyHandled.contains(key) { return }
        recentlyHandled.insert(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.recentlyHandled.remove(key)
        }

        guard url.pathExtension.lowercased() == "car" else {
            lastError = L("只能导入 .car 资源目录文件")
            return
        }
        _ = importFiles(at: [url])
    }

    private var recentlyHandled = Set<String>()

    /// Counts used by the receiver diagnostics screen.
    func pendingFileCounts() -> (inbox: Int, documents: Int, library: Int) {
        func count(in directory: URL) -> Int {
            let contents = (try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )) ?? []
            return contents.filter { $0.pathExtension.lowercased() == "car" }.count
        }
        return (count(in: AppPaths.inbox), count(in: AppPaths.documents), count(in: AppPaths.library))
    }

    nonisolated static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    nonisolated static func copyUsingCoordinator(from source: URL, to destination: URL) -> Bool {
        var coordinatorError: NSError?
        var success = false
        NSFileCoordinator().coordinate(readingItemAt: source, options: [.withoutChanges], error: &coordinatorError) { coordinatedURL in
            success = (try? FileManager.default.copyItem(at: coordinatedURL, to: destination)) != nil
        }
        return success
    }

    nonisolated static func uniqueDestination(for filename: String, in directory: URL) -> URL {
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension.isEmpty ? "car" : (filename as NSString).pathExtension
        var candidate = directory.appendingPathComponent(filename)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = directory.appendingPathComponent("\(base) \(index).\(ext)")
            index += 1
        }
        return candidate
    }

    // MARK: Installed app import

    /// Copies a `.car` that lives inside an installed app bundle into the library.
    /// Blocking file IO: call from a background queue.
    nonisolated static func copyCarFromApp(_ source: URL, preferredName: String) throws -> URL {
        AppPaths.createDirectoriesIfNeeded()
        let safe = preferredName.replacingOccurrences(of: "/", with: "-")
        let destination = uniqueDestination(for: safe, in: AppPaths.library)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    /// Registers a file that was already copied into the library and returns its document.
    @discardableResult
    func registerImportedFile(at url: URL) -> CarDocument? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        refresh()
        return CarDocument.make(url: url)
    }

    // MARK: App origins

    func origin(for document: CarDocument) -> AppCarOrigin? {
        appOrigins[document.url.lastPathComponent]
    }

    func origin(forCarPath carPath: String) -> (fileName: String, origin: AppCarOrigin)? {
        // Several library copies can point at the same app-bundle file
        // (older versions copied on every tap). Dictionary order is
        // arbitrary, so pick deterministically: the most recently
        // imported copy is the working copy everywhere.
        appOrigins
            .filter { $0.value.carPath == carPath }
            .max { lhs, rhs in
                if lhs.value.importedAt != rhs.value.importedAt {
                    return lhs.value.importedAt < rhs.value.importedAt
                }
                return lhs.key < rhs.key
            }
            .map { (fileName: $0.key, origin: $0.value) }
    }

    /// The library copy of an app-bundle `.car`, if one has been imported.
    func document(forCarPath carPath: String) -> CarDocument? {
        guard let match = origin(forCarPath: carPath) else { return nil }
        let url = AppPaths.library.appendingPathComponent(match.fileName)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return CarDocument.make(url: url)
    }

    /// Removes stale duplicate working copies of the same app-bundle
    /// .car (older versions copied on every replacement), keeping one.
    func pruneDuplicateCopies(forCarPath carPath: String, keeping fileName: String) {
        var changed = false
        for (name, origin) in appOrigins where origin.carPath == carPath && name != fileName {
            try? FileManager.default.removeItem(
                at: AppPaths.library.appendingPathComponent(name))
            appOrigins.removeValue(forKey: name)
            changed = true
        }
        if changed { saveOrigins(); refresh() }
    }

    /// Deletes every icon-editing working copy (files with a recorded
    /// app origin). Manually imported .car files are kept.
    @discardableResult
    func clearWorkingCopies() -> (count: Int, bytes: Int64) {
        var count = 0
        var bytes: Int64 = 0
        for (name, _) in appOrigins {
            let url = AppPaths.library.appendingPathComponent(name)
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber {
                bytes += size.int64Value
            }
            if (try? FileManager.default.removeItem(at: url)) != nil { count += 1 }
            thumbnails[name] = nil
        }
        appOrigins = [:]
        saveOrigins()
        refresh()
        return (count, bytes)
    }

    func setOrigin(_ origin: AppCarOrigin, for documentURL: URL) {
        appOrigins[documentURL.lastPathComponent] = origin
        saveOrigins()
    }

    /// Records that the library copy was written back to the app bundle.
    func markWrittenBack(_ documentURL: URL) {
        let name = documentURL.lastPathComponent
        guard var origin = appOrigins[name] else { return }
        origin.lastWrittenAt = Date()
        appOrigins[name] = origin
        saveOrigins()
    }

    private func loadOrigins() {
        guard let data = try? Data(contentsOf: originsURL),
              let decoded = try? JSONDecoder().decode([String: AppCarOrigin].self, from: data) else { return }
        appOrigins = decoded
    }

    private func saveOrigins() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(appOrigins) else { return }
        try? data.write(to: originsURL, options: .atomic)
    }

    // MARK: Mutations

    func delete(_ doc: CarDocument) {
        do {
            try FileManager.default.removeItem(at: doc.url)
            if appOrigins.removeValue(forKey: doc.url.lastPathComponent) != nil { saveOrigins() }
            thumbnails[doc.id] = nil
            refresh()
        } catch {
            lastError = String(format: L("删除失败：%@"), "\(error.localizedDescription)")
        }
    }

    func rename(_ doc: CarDocument, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != doc.name else { return }
        let safe = trimmed.replacingOccurrences(of: "/", with: "-")
        let destination = doc.url.deletingLastPathComponent().appendingPathComponent(safe).appendingPathExtension("car")
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            lastError = L("已存在同名文件")
            return
        }
        do {
            try FileManager.default.moveItem(at: doc.url, to: destination)
            if let origin = appOrigins.removeValue(forKey: doc.url.lastPathComponent) {
                appOrigins[destination.lastPathComponent] = origin
                saveOrigins()
            }
            thumbnails[doc.id] = nil
            refresh()
        } catch {
            lastError = String(format: L("重命名失败：%@"), "\(error.localizedDescription)")
        }
    }

    func duplicate(_ doc: CarDocument) {
        let destination = Self.uniqueDestination(for: doc.url.lastPathComponent, in: AppPaths.library)
        do {
            try FileManager.default.copyItem(at: doc.url, to: destination)
            refresh()
        } catch {
            lastError = String(format: L("复制失败：%@"), "\(error.localizedDescription)")
        }
    }
}
