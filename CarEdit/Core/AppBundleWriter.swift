import Foundation

/// Metadata stored next to each backup in `Documents/CarEdit/Backups`.
struct AppBackupInfo: Codable, Hashable, Identifiable {
    var fileName: String
    var carPath: String
    var appName: String
    var bundleID: String
    var createdAt: Date
    var originalOwner: UInt32
    var originalGroup: UInt32
    var originalMode: UInt16
    /// App version (CFBundleShortVersionString) when the backup was
    /// taken. Optional for pre-v1.8.32 records.
    var appVersion: String?

    var id: String { fileName }
    var fileURL: URL { AppPaths.backups.appendingPathComponent(fileName) }

    var metadataURL: URL {
        AppPaths.backups.appendingPathComponent((fileName as NSString).deletingPathExtension + ".json")
    }
}

/// Writes a library `.car` back over the file inside an installed app bundle.
///
/// The Terminus engine only allows bundle writes while its "bundle window" is
/// open, and the file has to belong to the current user for Unix permissions
/// to allow the write. Order used here:
///
///   backup → open window → take ownership → overwrite in place → restore
///   owner → close window
///
/// Every step is undone if the next one fails, and the backup taken first can
/// be restored at any time (also after a restart).
final class AppBundleWriter {
    static let shared = AppBundleWriter()

    struct WriteResult {
        let backup: AppBackupInfo
        let ownershipChanges: Int
    }

    private struct WriteFailure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private let queue = DispatchQueue(label: "com.trollstorex.caredit.bundle-writer", qos: .userInitiated)
    /// A kernel session can take a while on its first run of a launch.
    private let engineTimeout: TimeInterval = 300

    private init() {}

    // MARK: Public

    /// Writes `libraryFile` over the app-bundle file recorded in `origin`.
    func writeBack(libraryFile: URL, origin: AppCarOrigin,
                   completion: @escaping (Result<WriteResult, Error>) -> Void) {
        queue.async {
            let result = Result {
                try self.performWrite(source: libraryFile, destinationPath: origin.carPath,
                                      appName: origin.appName, bundleID: origin.bundleID,
                                      recordOriginal: true)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Writes a backup back over the app-bundle file it was taken from.
    /// Restoring never creates a new backup: the recorded original is
    /// the one and only backup for the app.
    func restore(backup: AppBackupInfo, currentCarPath: String? = nil,
                 completion: @escaping (Result<WriteResult, Error>) -> Void) {
        queue.async {
            let result = Result {
                // The app may have updated since the backup was recorded;
                // write to its current bundle path when known.
                try self.performWrite(source: backup.fileURL,
                                      destinationPath: currentCarPath ?? backup.carPath,
                                      appName: backup.appName, bundleID: backup.bundleID,
                                      recordOriginal: false, knownBackup: backup)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Manually archives an installed app's current bundle `.car` as its
    /// recorded original (备份 tab), without modifying anything. If an
    /// original is already recorded it is returned unchanged — archives
    /// are never overwritten.
    func archiveOriginal(appName: String, bundleID: String, carPath: String,
                         completion: @escaping (Result<AppBackupInfo, Error>) -> Void) {
        queue.async {
            let result = Result { () -> AppBackupInfo in
                AppPaths.createDirectoriesIfNeeded()
                var st = stat()
                guard lstat(carPath, &st) == 0 else {
                    throw WriteFailure(message: String(format: L("无法读取 App 包里的 car（errno %@），请先开启引擎访问"), "\(errno)"))
                }
                return try self.ensureOriginalBackup(
                    bundleID: bundleID, appName: appName,
                    destinationPath: carPath,
                    owner: st.st_uid, group: st.st_gid, mode: st.st_mode)
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    /// Deletes an archive: file, metadata and registry record.
    func deleteBackup(_ info: AppBackupInfo) {
        let fm = FileManager.default
        try? fm.removeItem(at: info.fileURL)
        try? fm.removeItem(at: info.metadataURL)
        var registry = loadRegistry()
        if registry[info.bundleID]?.fileName == info.fileName {
            registry[info.bundleID] = nil
            saveRegistry(registry)
        }
    }

    /// Backups recorded for one app-bundle car path, newest first.
    func backups(forCarPath carPath: String) -> [AppBackupInfo] {
        allBackups().filter { $0.carPath == carPath }
    }

    /// The recorded original `.car` for an app: the backup taken
    /// before CarEdit first modified it, registered by bundleID in
    /// `Backups/originals.json`. It is recorded once and never
    /// overwritten by later modifications, so restore always returns
    /// to the true original — even after the app updates and its
    /// container path changes.
    /// Deletes every archived original .car backup and the registry.
    /// After this, modified apps can no longer be restored to their
    /// true original; the next edit archives the current file instead.
    @discardableResult
    func clearAllBackups() -> (count: Int, bytes: Int64) {
        var count = 0
        var bytes: Int64 = 0
        let files = (try? FileManager.default.contentsOfDirectory(
            at: AppPaths.backups, includingPropertiesForKeys: [.fileSizeKey])) ?? []
        for url in files {
            if url.pathExtension.lowercased() == "car" {
                count += 1
                if let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize {
                    bytes += Int64(size)
                }
            }
            try? FileManager.default.removeItem(at: url)
        }
        return (count, bytes)
    }

    func originalBackup(forBundleID bundleID: String) -> AppBackupInfo? {
        if let recorded = loadRegistry()[bundleID],
           FileManager.default.fileExists(atPath: recorded.fileURL.path) {
            return recorded
        }
        // Adopt a pre-registry backup: the earliest one for this app.
        let legacy = allBackups().filter { $0.bundleID == bundleID }.last
        if let legacy {
            var registry = loadRegistry()
            registry[bundleID] = legacy
            saveRegistry(registry)
        }
        return legacy
    }

    func originalBackup(forCarPath carPath: String) -> AppBackupInfo? {
        backups(forCarPath: carPath).last
    }

    // MARK: Originals registry

    private var registryURL: URL {
        AppPaths.backups.appendingPathComponent("originals.json")
    }

    private func loadRegistry() -> [String: AppBackupInfo] {
        guard let data = try? Data(contentsOf: registryURL),
              let decoded = try? JSONDecoder().decode([String: AppBackupInfo].self, from: data)
        else { return [:] }
        return decoded
    }

    private func saveRegistry(_ registry: [String: AppBackupInfo]) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(registry) {
            try? data.write(to: registryURL, options: .atomic)
        }
    }

    /// Returns the recorded original for `bundleID`, creating and
    /// recording it from the current bundle file only when none exists
    /// yet. An existing record (and its file) is never overwritten.
    /// App version recorded in the bundle's Info.plist next to the car.
    private func bundleVersion(forCarPath carPath: String) -> String? {
        let infoPath = (carPath as NSString).deletingLastPathComponent + "/Info.plist"
        guard let info = NSDictionary(contentsOfFile: infoPath),
              let version = info["CFBundleShortVersionString"] as? String,
              !version.isEmpty else { return nil }
        return version
    }

    private func ensureOriginalBackup(bundleID: String, appName: String,
                                      destinationPath: String,
                                      owner: UInt32, group: UInt32,
                                      mode: UInt16) throws -> AppBackupInfo {
        let currentVersion = bundleVersion(forCarPath: destinationPath)
        if let existing = originalBackup(forBundleID: bundleID) {
            // App updated since the backup: the bundle now holds the new
            // version's pristine car, and the old backup must never be
            // restored into it. Archive the old backup aside and record
            // the current bundle car as the new original.
            if let recorded = existing.appVersion, let currentVersion,
               recorded != currentVersion {
                let fm = FileManager.default
                let archivedName = "\(existing.fileName).v\(recorded)"
                try? fm.removeItem(at: AppPaths.backups.appendingPathComponent(archivedName))
                try? fm.moveItem(at: existing.fileURL,
                                 to: AppPaths.backups.appendingPathComponent(archivedName))
                try? fm.removeItem(at: existing.metadataURL)
                var registry = loadRegistry()
                registry[bundleID] = nil
                saveRegistry(registry)
            } else {
                return existing
            }
        }
        let fm = FileManager.default
        let baseName = (destinationPath as NSString).lastPathComponent
            .replacingOccurrences(of: "/", with: "-")
        let safeBundle = bundleID.isEmpty ? "unknown" : bundleID
        let backupName = "\(safeBundle)-original-\(baseName)"
        let backupURL = AppPaths.backups.appendingPathComponent(backupName)
        if !fm.fileExists(atPath: backupURL.path) {
            do {
                try fm.copyItem(at: URL(fileURLWithPath: destinationPath), to: backupURL)
            } catch {
                throw WriteFailure(message: String(format: L("备份原始 car 失败：%@"), "\(error.localizedDescription)"))
            }
        }
        let info = AppBackupInfo(
            fileName: backupName, carPath: destinationPath, appName: appName,
            bundleID: bundleID, createdAt: Date(),
            originalOwner: owner, originalGroup: group, originalMode: mode,
            appVersion: currentVersion
        )
        Self.writeMetadata(info)
        var registry = loadRegistry()
        registry[bundleID] = info
        saveRegistry(registry)
        return info
    }

    /// Every backup in `Documents/CarEdit Backups`, newest first.
    func allBackups() -> [AppBackupInfo] {
        let fm = FileManager.default
        let files = (try? fm.contentsOfDirectory(at: AppPaths.backups, includingPropertiesForKeys: nil)) ?? []
        var result: [AppBackupInfo] = []
        for url in files where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let info = try? JSONDecoder().decode(AppBackupInfo.self, from: data),
                  fm.fileExists(atPath: info.fileURL.path) else { continue }
            result.append(info)
        }
        return result.sorted { $0.createdAt > $1.createdAt }
    }

    // MARK: Write

    private func performWrite(source: URL, destinationPath: String, appName: String,
                              bundleID: String, recordOriginal: Bool,
                              knownBackup: AppBackupInfo? = nil) throws -> WriteResult {
        AppPaths.createDirectoriesIfNeeded()
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else {
            throw WriteFailure(message: String(format: L("找不到要写入的文件：%@"), "\(source.lastPathComponent)"))
        }
        guard fm.fileExists(atPath: destinationPath) else {
            throw WriteFailure(message: L("App 包里的原文件不存在（App 可能已更新或卸载）"))
        }

        // 1. Original ownership of the file inside the app bundle.
        var st = stat()
        guard lstat(destinationPath, &st) == 0 else {
            throw WriteFailure(message: String(format: L("无法读取原文件属性（errno %@）"), "\(errno)"))
        }
        let originalOwner = st.st_uid
        let originalGroup = st.st_gid
        let originalMode = st.st_mode

        // 2. Record the app's original .car before anything is touched.
        //    Only the first modification creates it; later writes reuse
        //    the recorded original and never overwrite it. Restoring
        //    creates no backup at all.
        let info: AppBackupInfo
        if recordOriginal {
            info = try ensureOriginalBackup(
                bundleID: bundleID, appName: appName,
                destinationPath: destinationPath,
                owner: originalOwner, group: originalGroup, mode: originalMode)
        } else if let knownBackup {
            info = knownBackup
        } else {
            info = AppBackupInfo(
                fileName: "", carPath: destinationPath, appName: appName,
                bundleID: bundleID, createdAt: Date(),
                originalOwner: originalOwner, originalGroup: originalGroup,
                originalMode: originalMode)
        }

        // 3. Open the bundle write window. Closed again in the defer below.
        guard waitForWindow(open: true) else {
            throw WriteFailure(message: String(format: L("无法打开 App 包写入窗口：%@"), "\(TerminusController.ownershipError)"))
        }
        defer { _ = waitForWindow(open: false) }

        // 4. Make the file ours so Unix permissions let us write it.
        let ownership = waitForOwnership(paths: [destinationPath], owner: nil, group: nil)
        guard ownership != -1 else {
            throw WriteFailure(message: String(format: L("无法取得文件所有权：%@"), "\(TerminusController.ownershipError)"))
        }
        // "0 changed" is not success unless the file is already ours;
        // otherwise the overwrite below fails with a bare errno.
        var afterTake = stat()
        if lstat(destinationPath, &afterTake) == 0, afterTake.st_uid != getuid() {
            throw WriteFailure(message: String(format: L("文件所有权没有真正转移（仍属于 uid %@）：%@"), "\(afterTake.st_uid)", "\(TerminusController.ownershipError)"))
        }

        // 5. Overwrite in place: same inode, no directory write permission needed.
        let data: Data
        do {
            data = try Data(contentsOf: source)
        } catch {
            _ = waitForOwnership(paths: [destinationPath], owner: originalOwner, group: originalGroup)
            throw WriteFailure(message: String(format: L("读取要写入的文件失败：%@"), "\(error.localizedDescription)"))
        }
        do {
            try Self.overwrite(path: destinationPath, data: data)
            // Read back and compare: a write that silently did not land
            // must be reported, not celebrated as "已写回".
            let written = try Data(contentsOf: URL(fileURLWithPath: destinationPath))
            guard written == data else {
                throw WriteFailure(message: String(format: L("写回后校验不一致（写入 %@ 字节，读回 %@ 字节），App 包里的文件可能没有真正被替换"), "\(data.count)", "\(written.count)"))
            }
        } catch let failure as WriteFailure {
            _ = waitForOwnership(paths: [destinationPath], owner: originalOwner, group: originalGroup)
            throw failure
        } catch {
            _ = waitForOwnership(paths: [destinationPath], owner: originalOwner, group: originalGroup)
            throw WriteFailure(message: String(format: L("写入失败：%@"), "\(error.localizedDescription)"))
        }

        // 6. Put the original owner back.
        let restored = waitForOwnership(paths: [destinationPath], owner: originalOwner, group: originalGroup)
        guard restored != -1 else {
            throw WriteFailure(message: String(format: L("已写入，但还原文件所有者失败：%@。可在列表里用备份还原"), "\(TerminusController.ownershipError)"))
        }
        return WriteResult(backup: info, ownershipChanges: ownership)
    }

    // MARK: Engine helpers (blocking, only called on `queue`)

    private func waitForWindow(open: Bool) -> Bool {
        let semaphore = DispatchSemaphore(value: 0)
        var ok = false
        TerminusController.shared.setBundleWindow(open) { result in
            ok = result
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + engineTimeout) == .timedOut { return false }
        return ok
    }

    /// `owner == nil` takes ownership for the current user; otherwise sets the
    /// given owner / group back. Returns how many paths changed, -1 on failure.
    private func waitForOwnership(paths: [String], owner: uid_t?, group: gid_t?) -> Int {
        let semaphore = DispatchSemaphore(value: 0)
        var changed = -2
        if let owner {
            TerminusController.shared.setOwner(paths, owner: owner, group: group ?? gid_t.max) { value in
                changed = Int(value)
                semaphore.signal()
            }
        } else {
            TerminusController.shared.takeOwnership(paths) { value in
                changed = Int(value)
                semaphore.signal()
            }
        }
        if semaphore.wait(timeout: .now() + engineTimeout) == .timedOut { return -1 }
        return changed
    }

    // MARK: File helpers

    private static func overwrite(path: String, data: Data) throws {
        let fd = open(path, O_WRONLY | O_TRUNC)
        guard fd >= 0 else {
            throw WriteFailure(message: String(format: L("打开文件失败（errno %@）"), "\(errno)"))
        }
        defer { close(fd) }
        var written = 0
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            while written < data.count {
                let n = write(fd, base.advanced(by: written), data.count - written)
                if n <= 0 {
                    if errno == EINTR { continue }
                    throw WriteFailure(message: String(format: L("写入失败（errno %@）"), "\(errno)"))
                }
                written += n
            }
        }
        guard fsync(fd) == 0 else {
            throw WriteFailure(message: String(format: L("写入后同步失败（errno %@）"), "\(errno)"))
        }
        // Force blocks to the device, not just the buffer cache, so a
        // reboot cannot resurrect the old .car.
        _ = fcntl(fd, F_FULLFSYNC)
    }

    private static func writeMetadata(_ info: AppBackupInfo) {
        let url = AppPaths.backups.appendingPathComponent(
            (info.fileName as NSString).deletingPathExtension + ".json")
        if let data = try? JSONEncoder().encode(info) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        return formatter.string(from: Date())
    }
}
