import Foundation

/// Folder layout inside the app container. Everything CarEdit stores
/// lives under `Documents/CarEdit/` so the Documents root stays clean:
///
///   CarEdit/
///     Library/    working copies of .car files
///     Backups/    original .car backups + originals registry
///     Exports/    exported files
///     Logs/       diagnostic reports
///     IconCache/  decoded icons of installed apps (one folder per bundle ID)
enum AppPaths {
    static var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    /// Single root folder for all CarEdit data.
    static var root: URL {
        documents.appendingPathComponent("CarEdit", isDirectory: true)
    }

    static var library: URL {
        root.appendingPathComponent("Library", isDirectory: true)
    }

    static var exports: URL {
        root.appendingPathComponent("Exports", isDirectory: true)
    }

    /// Where iOS drops files handed over by other apps ("Copy to CarEdit").
    /// This one is created by the system and must stay at the root.
    static var inbox: URL {
        documents.appendingPathComponent("Inbox", isDirectory: true)
    }

    /// Diagnostic reports from the Terminus engine (sandbox escape logs).
    static var logs: URL {
        root.appendingPathComponent("Logs", isDirectory: true)
    }

    /// Copies of original app-bundle .car files taken before writing back.
    static var backups: URL {
        root.appendingPathComponent("Backups", isDirectory: true)
    }

    /// Decoded home-screen icons of installed apps (a light.png / dark.png
    /// pair per bundle ID), so the installed-apps list does not have to
    /// re-parse every app's Assets.car on each launch.
    static var iconCache: URL {
        root.appendingPathComponent("IconCache", isDirectory: true)
    }

    static func createDirectoriesIfNeeded() {
        migrateLegacyLayoutIfNeeded()
        for url in [root, library, exports, inbox, logs, backups, iconCache] {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        }
    }

    /// Moves the pre-v1.7.7 folders (Documents/CarLibrary,
    /// "CarEdit Backups", ...) into Documents/CarEdit/. Runs once;
    /// afterwards the legacy folders no longer exist.
    private static func migrateLegacyLayoutIfNeeded() {
        let fm = FileManager.default
        let legacy: [(old: String, new: URL)] = [
            ("CarLibrary", library),
            ("CarEdit Backups", backups),
            ("CarEdit Exports", exports),
            ("CarEdit Logs", logs),
        ]
        for (oldName, destination) in legacy {
            let source = documents.appendingPathComponent(oldName, isDirectory: true)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDir), isDir.boolValue else { continue }
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            if !fm.fileExists(atPath: destination.path) {
                try? fm.moveItem(at: source, to: destination)
            } else {
                // Both exist: move items across, never overwriting.
                let items = (try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: nil)) ?? []
                for item in items {
                    var target = destination.appendingPathComponent(item.lastPathComponent)
                    if fm.fileExists(atPath: target.path) {
                        let base = (item.lastPathComponent as NSString).deletingPathExtension
                        let ext = (item.lastPathComponent as NSString).pathExtension
                        target = destination.appendingPathComponent(
                            ext.isEmpty ? "\(base) (migrated)" : "\(base) (migrated).\(ext)")
                    }
                    try? fm.moveItem(at: item, to: target)
                }
                try? fm.removeItem(at: source)
            }
        }
        // Origins registry used to sit in the Documents root.
        let oldOrigins = documents.appendingPathComponent("CarEdit App Origins.json")
        let newOrigins = root.appendingPathComponent("CarEdit App Origins.json")
        if fm.fileExists(atPath: oldOrigins.path), !fm.fileExists(atPath: newOrigins.path) {
            try? fm.createDirectory(at: root, withIntermediateDirectories: true)
            try? fm.moveItem(at: oldOrigins, to: newOrigins)
        }
    }
}
