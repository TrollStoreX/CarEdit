import Foundation
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var documents: [CarDocument] = []
    @Published private(set) var thumbnails: [String: UIImage] = [:]
    @Published var lastError: String?

    static var libraryDirectory: URL { AppPaths.library }
    static var exportDirectory: URL { AppPaths.exports }

    init() {
        Self.createDirectoriesIfNeeded()
        refresh()
    }

    static func createDirectoriesIfNeeded() {
        AppPaths.createDirectoriesIfNeeded()
    }

    // MARK: Listing

    func refresh() {
        Self.createDirectoriesIfNeeded()
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: Self.libraryDirectory,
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

    @discardableResult
    func importFile(at url: URL) -> CarDocument? {
        let didStart = url.startAccessingSecurityScopedResource()
        defer { if didStart { url.stopAccessingSecurityScopedResource() } }

        guard url.pathExtension.lowercased() == "car" else {
            lastError = "只能导入 .car 资源目录文件"
            return nil
        }

        let destination = uniqueDestination(for: url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            lastError = "导入失败：\(error.localizedDescription)"
            return nil
        }

        let doc = CarDocument.make(url: destination)
        refresh()
        return doc
    }

    func importFiles(at urls: [URL]) {
        var imported = 0
        for url in urls where importFile(at: url) != nil {
            imported += 1
        }
        if imported > 0 { refresh() }
    }

    /// Copy an already-accessible file (e.g. dropped into our Documents folder).
    @discardableResult
    func adoptFile(at url: URL) -> CarDocument? {
        guard url.pathExtension.lowercased() == "car" else { return nil }
        if url.deletingLastPathComponent().standardizedFileURL == Self.libraryDirectory.standardizedFileURL {
            refresh()
            return documents.first { $0.url.standardizedFileURL == url.standardizedFileURL }
        }
        let destination = uniqueDestination(for: url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            lastError = "导入失败：\(error.localizedDescription)"
            return nil
        }
        refresh()
        return CarDocument.make(url: destination)
    }

    private func uniqueDestination(for filename: String) -> URL {
        let base = (filename as NSString).deletingPathExtension
        let ext = (filename as NSString).pathExtension.isEmpty ? "car" : (filename as NSString).pathExtension
        var candidate = Self.libraryDirectory.appendingPathComponent(filename)
        var index = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = Self.libraryDirectory.appendingPathComponent("\(base) \(index).\(ext)")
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
        let destination = uniqueDestination(for: doc.url.lastPathComponent)
        do {
            try FileManager.default.copyItem(at: doc.url, to: destination)
            refresh()
        } catch {
            lastError = "复制失败：\(error.localizedDescription)"
        }
    }

    func revealPath(of doc: CarDocument) -> URL {
        doc.url
    }
}
