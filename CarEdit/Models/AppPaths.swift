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

    /// Where iOS drops files handed over by other apps ("Copy to CarEdit").
    static var inbox: URL {
        documents.appendingPathComponent("Inbox", isDirectory: true)
    }

    /// Diagnostic reports from the Terminus engine (sandbox escape logs).
    static var logs: URL {
        documents.appendingPathComponent("CarEdit Logs", isDirectory: true)
    }

    /// Copies of original app-bundle .car files taken before writing back.
    static var backups: URL {
        documents.appendingPathComponent("CarEdit Backups", isDirectory: true)
    }

    static func createDirectoriesIfNeeded() {
        for url in [library, exports, inbox, logs, backups] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }
}
