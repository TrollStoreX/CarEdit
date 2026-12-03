import Foundation
import UIKit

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

    init() {
        AppPaths.createDirectoriesIfNeeded()
        importInboxIfNeeded()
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
                copied = false
                failure = error.localizedDescription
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
            lastError = "导入失败：\(failure)"
        }
        if imported > 0 { refresh() }
        return imported
    }

    /// Anything the system dropped into Documents/Inbox (share sheet, "Copy to CarEdit").
    func importInboxIfNeeded() {
        let inbox = AppPaths.inbox
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: inbox,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else { return }

        let cars = contents.filter { $0.pathExtension.lowercased() == "car" }
        guard !cars.isEmpty else { return }
        _ = importFiles(at: cars)
    }

    /// Called by the app delegate *and* SwiftUI's onOpenURL when another app hands us
    /// a document. Both may fire for the same URL; the short-lived set below keeps the
    /// file from being imported twice.
    func receive(_ url: URL) {
        let key = url.standardizedFileURL.path
        if recentlyHandled.contains(key) { return }
        recentlyHandled.insert(key)
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.recentlyHandled.remove(key)
        }

        guard url.pathExtension.lowercased() == "car" else {
            lastError = "只能导入 .car 资源目录文件"
            return
        }
        _ = importFiles(at: [url])
    }

    private var recentlyHandled = Set<String>()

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

    // MARK: Mutations

    func delete(_ doc: CarDocument) {
        do {
            try FileManager.default.removeItem(at: doc.url)
            thumbnails[doc.id] = nil
            refresh()
        } catch {
            lastError = "删除失败：\(error.localizedDescription)"
        }
    }

    func rename(_ doc: CarDocument, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != doc.name else { return }
        let safe = trimmed.replacingOccurrences(of: "/", with: "-")
        let destination = doc.url.deletingLastPathComponent().appendingPathComponent(safe).appendingPathExtension("car")
        guard !FileManager.default.fileExists(atPath: destination.path) else {
            lastError = "已存在同名文件"
            return
        }
        do {
            try FileManager.default.moveItem(at: doc.url, to: destination)
            thumbnails[doc.id] = nil
            refresh()
        } catch {
            lastError = "重命名失败：\(error.localizedDescription)"
        }
    }

    func duplicate(_ doc: CarDocument) {
        let destination = Self.uniqueDestination(for: doc.url.lastPathComponent, in: AppPaths.library)
        do {
            try FileManager.default.copyItem(at: doc.url, to: destination)
            refresh()
        } catch {
            lastError = "复制失败：\(error.localizedDescription)"
        }
    }
}
