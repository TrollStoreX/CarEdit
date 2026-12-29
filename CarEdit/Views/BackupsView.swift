import SwiftUI

/// 备份 tab: archives of installed apps' original `.car` files. The first
/// modification of an app records its original here automatically (never
/// overwritten); an original can also be archived manually below before
/// touching anything. Restore writes the archive back into the bundle.
@MainActor
struct BackupsView: View {
    /// True while the 备份 tab is selected; the page stays alive across
    /// tab switches, so reload on becoming active instead of onAppear.
    var isActive: Bool = true
    @ObservedObject private var cache = InstalledAppsCache.shared
    @State private var backups: [AppBackupInfo] = []
    @State private var toast: String?
    @State private var busyBundleID: String?
    @State private var restoreTarget: AppBackupInfo?
    @State private var deleteTarget: AppBackupInfo?
    @State private var showNeoSpring = false
    @State private var respringDiagnostic: String?

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        archivedSection
                        archiveMoreSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 6)
                    .padding(.bottom, 110)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle("备份")
            .navigationBarTitleDisplayMode(.large)
            .toast($toast)
            .fullScreenCover(isPresented: $showNeoSpring) {
                NeoSpringView(diagnostic: respringDiagnostic)
            }
            .confirmationDialog(
                "恢复 \(restoreTarget?.appName ?? "") 的原始 car？",
                isPresented: Binding(get: { restoreTarget != nil },
                                     set: { if !$0 { restoreTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button("恢复并注销桌面") {
                    if let target = restoreTarget { restore(target, respring: true) }
                    restoreTarget = nil
                }
                Button("仅恢复，稍后注销") {
                    if let target = restoreTarget { restore(target, respring: false) }
                    restoreTarget = nil
                }
                Button("取消", role: .cancel) { restoreTarget = nil }
            } message: {
                Text("存档的原始 .car 会写回 App 包，图标回到修改前。存档本身保留，可反复恢复。注销桌面会让主屏短暂黑屏重载。")
            }
            .confirmationDialog(
                "删除 \(deleteTarget?.appName ?? "") 的存档？",
                isPresented: Binding(get: { deleteTarget != nil },
                                     set: { if !$0 { deleteTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除存档", role: .destructive) {
                    if let target = deleteTarget {
                        AppBundleWriter.shared.deleteBackup(target)
                        reload()
                        toast = "存档已删除"
                    }
                    deleteTarget = nil
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("删除后将无法再恢复这个 App 的原始 car；下次修改时会重新存档当时的文件（可能已是改过的）。")
            }
            .onAppear { reload() }
            .onChange(of: isActive) { active in
                if active { reload() }
            }
        }
    }

    private func reload() {
        backups = AppBundleWriter.shared.allBackups()
    }

    // MARK: Archived originals

    private var archivedSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: "已存档的原始 car", systemImage: "archivebox.fill")
            if backups.isEmpty {
                Text("还没有存档。第一次修改某个已安装 App 的图标时，它的原始 .car 会自动存档到这里，永不覆盖；也可以在下方手动存档。")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2)
            } else {
                ForEach(backups) { backup in
                    backupRow(backup)
                }
            }
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
    }

    private func backupRow(_ backup: AppBackupInfo) -> some View {
        let size = (try? FileManager.default.attributesOfItem(atPath: backup.fileURL.path))?[.size] as? Int64 ?? 0
        return HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 40, height: 40)
                Image(systemName: "doc.zipper")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(backup.appName.isEmpty ? backup.bundleID : backup.appName)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text("\(backup.bundleID) · \(Format.bytes(size)) · \(Format.date(backup.createdAt))存档")
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if busyBundleID == backup.bundleID {
                ProgressView()
            } else {
                Menu {
                    Button {
                        restoreTarget = backup
                    } label: {
                        Label("恢复原始 car", systemImage: "arrow.uturn.backward")
                    }
                    Button {
                        SharePresenter.present(backup.fileURL)
                    } label: {
                        Label("导出存档", systemImage: "square.and.arrow.up")
                    }
                    Divider()
                    Button(role: .destructive) {
                        deleteTarget = backup
                    } label: {
                        Label("删除存档", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 36, height: 40)
                        .contentShape(Rectangle())
                }
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Theme.cardFill.opacity(0.7))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
        )
    }

    // MARK: Archive more

    private var archiveMoreSection: some View {
        let archivedIDs = Set(backups.map(\.bundleID))
        let candidates = cache.apps.filter { !$0.cars.isEmpty }
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: "存档已安装 App 的原始 car", systemImage: "tray.and.arrow.down.fill")
            if candidates.isEmpty {
                Text("先到首页打开「已安装 App」扫描一次，这里就能逐个存档它们的原始 .car。")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineSpacing(2)
            } else {
                ForEach(candidates) { app in
                    HStack(spacing: 12) {
                        AppIconBadge(app: app)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(app.name)
                                .font(.system(size: 15, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            Text(app.bundleID)
                                .font(.system(size: 11, design: .rounded))
                                .foregroundStyle(Theme.textTertiary)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        if archivedIDs.contains(app.bundleID) {
                            Label("已存档", systemImage: "checkmark.circle.fill")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundStyle(Theme.mint)
                        } else if busyBundleID == app.bundleID {
                            ProgressView()
                        } else {
                            Button("存档") { archive(app) }
                                .buttonStyle(SecondaryGlassButtonStyle())
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
    }

    // MARK: Actions

    private func archive(_ app: InstalledApp) {
        guard let car = app.cars.first else { return }
        busyBundleID = app.bundleID
        AppBundleWriter.shared.archiveOriginal(
            appName: app.name, bundleID: app.bundleID, carPath: car.url.path
        ) { result in
            busyBundleID = nil
            switch result {
            case .success:
                reload()
                toast = "已存档 \(app.name) 的原始 car"
            case .failure(let error):
                toast = "存档失败：\(error.localizedDescription)"
            }
        }
    }

    private func restore(_ backup: AppBackupInfo, respring: Bool) {
        // Write to the app's current bundle path when the scan knows it
        // (container paths change across app updates).
        let currentPath = cache.apps.first { $0.bundleID == backup.bundleID }?.cars.first?.url.path
        busyBundleID = backup.bundleID
        AppBundleWriter.shared.restore(backup: backup, currentCarPath: currentPath) { result in
            busyBundleID = nil
            switch result {
            case .success:
                IconCache.invalidate(bundleID: backup.bundleID)
                AppIconImageProvider.invalidate(bundleID: backup.bundleID)
                if respring {
                    toast = "已恢复 \(backup.appName) 的原始 car，正在注销桌面"
                    if let problem = Respring.now() {
                        respringDiagnostic = problem
                        showNeoSpring = true
                    }
                } else {
                    toast = "已恢复 \(backup.appName) 的原始 car，注销桌面或重启后生效"
                }
            case .failure(let error):
                toast = "恢复失败：\(error.localizedDescription)"
            }
        }
    }
}
