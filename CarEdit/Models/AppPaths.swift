import Foundation

/// Folder layout inside the app container.
enum AppPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    static var library: URL {
        documents.appendingPathComponent("CarLibrary", isDirectory: true)
    }

    static var exports: URL {
        documents.appendingPathComponent("CarEdit Exports", isDirectory: true)
    }

    static func createDirectoriesIfNeeded() {
        for url in [library, exports] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
