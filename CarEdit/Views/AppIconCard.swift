import SwiftUI
import UIKit
import PhotosUI

struct IconReplaceRequest: Identifiable {
    let id = UUID()
    let slot: AppIconSlot
    let snapshot: AppIconSnapshot
}

/// The "App 图标" quick-edit card at the top of an app page: shows the current
/// 亮色 / 深色 home-screen icon straight from the bundle; tapping one opens
/// the replace sheet. Applying a new icon modifies the installed app
/// directly: the original `.car` is backed up automatically, then the
/// edited copy is written back into the bundle in the same step.
/// 「恢复原始 car」 restores that first backup at any time.
@MainActor
struct AppIconCard: View {
    let app: InstalledApp
    @ObservedObject var library: LibraryStore

    @State private var snapshot: AppIconSnapshot?
    @State private var isLoading = true
    @State private var request: IconReplaceRequest?
    @State private var toast: String?
    @State private var isBusy = false
    @State private var busyText = ""
    @State private var confirmWrite = false
    @State private var confirmRestore = false
    @State private var alertTitle = ""
    @State private var alertMessage: String?
    /// Success alerts offer an immediate respring so the new icon shows
    /// without rebooting.
    @State private var alertOffersRespring = false
    @State private var showNeoSpring = false
    @State private var respringDiagnostic: String?

    // MARK: Derived state

    private var car: AppCarFile? {
        if let snapshot, let match = app.cars.first(where: { $0.relativePath == snapshot.carRelativePath }) {
            return match
        }
        return app.cars.first
    }

    private var origin: AppCarOrigin? {
        guard let car else { return nil }
        return library.origin(forCarPath: car.url.path)?.origin
    }

    private var libraryCopy: CarDocument? {
        guard let car else { return nil }
        return library.document(forCarPath: car.url.path)
    }

    private var hasPendingChanges: Bool {
        guard let doc = libraryCopy else { return false }
        guard let written = origin?.lastWrittenAt else { return true }
        return doc.modified > written
    }

    private var backups: [AppBackupInfo] {
        guard let car else { return [] }
        return AppBundleWriter.shared.backups(forCarPath: car.url.path)
    }

    /// The recorded original `.car` (first backup for this app, by
    /// bundleID; never overwritten by later modifications).
    private var originalBackup: AppBackupInfo? {
        AppBundleWriter.shared.originalBackup(forBundleID: app.bundleID)
    }

    var body: some View {
        ZStack {
            content
            if isBusy { busyOverlay }
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
        .toast($toast)
        .fullScreenCover(isPresented: $showNeoSpring) {
            NeoSpringView(diagnostic: respringDiagnostic)
        }
        .sheet(item: $request) { req in
            IconReplaceSheet(slot: req.slot, snapshot: req.snapshot) { image in
                apply(slot: req.slot, image: image)
            }
        }
        .alert(alertTitle, isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil; alertOffersRespring = false } }
        )) {
            if alertOffersRespring {
                Button(L("注销桌面立即生效")) {
                    alertMessage = nil
                    alertOffersRespring = false
                    respringNow()
                }
                Button(L("稍后"), role: .cancel) {
                    alertMessage = nil
                    alertOffersRespring = false
                }
            } else {
                Button(L("好"), role: .cancel) { alertMessage = nil }
            }
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog(
            String(format: L("写回 %@ 的 App 包？"), "\(app.name)"),
            isPresented: $confirmWrite,
            titleVisibility: .visible
        ) {
            Button(L("写回 App 包")) { writeBack() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(String(format: L("建议先杀掉 %@ 的进程。写入会替换 App 包里的 %@ 并破坏它的资源签名；原始 .car 已自动备份，可用「恢复原始 car」恢复。写回后需要重启设备才能看到新图标。"), "\(app.name)", "\(car?.name ?? ".car")"))
        }
        .confirmationDialog(
            L("恢复原始 car？"),
            isPresented: $confirmRestore,
            titleVisibility: .visible
        ) {
            Button(L("恢复原始 car"), role: .destructive) { restoreOriginal() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            if let original = originalBackup {
                if let recorded = original.appVersion, !app.version.isEmpty,
                   recorded != app.version {
                    Text(String(format: L("⚠ 这份备份是 App %@ 版的原始 car，当前 App 是 %@ 版。把旧版 car 写进新版 App 可能导致图标错乱或 App 打不开。建议先改一次图标，备份会自动刷新为当前版本。"), "\(recorded)", "\(app.version)"))
                } else {
                    Text(String(format: L("会用首次修改前自动备份的原始 %@（%@）覆盖 App 包里现在的版本，图标恢复原样，资料库副本也会同步恢复。重启设备后生效。"), "\(car?.name ?? ".car")", "\(original.fileName)"))
                }
            }
        }
        .onAppear { loadSnapshot() }
    }

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "app.badge")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                Text(L("App 图标"))
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                if isLoading { ProgressView().controlSize(.small).tint(Theme.textSecondary) }
            }

            if isLoading {
                Text(L("正在读取图标…"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            } else if let snapshot {
                verdictBanner(snapshot)
                HStack(spacing: 12) {
                    iconTile(.light, snapshot: snapshot)
                    iconTile(.dark, snapshot: snapshot)
                }
                footer(snapshot)
            } else {
                // Facet-style preflight: no icon renditions in the car
                // means the icon lives elsewhere (loose PNG) and editing
                // the car cannot change it — say so and offer no apply.
                Label(L("这个 App 的图标不在 Assets.car 里（多半是散装 PNG），改 .car 无法替换它的图标。"),
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Preflight verdict shown above the tiles, Facet-style: whether
    /// replacing this app's icon through the .car will actually work,
    /// before the user picks an image — not buried in the footer.
    @ViewBuilder
    private func verdictBanner(_ snapshot: AppIconSnapshot) -> some View {
        if snapshot.pixelIconCount == 0 && snapshot.internalLinkIconCount == 0 {
            Label(L("图标无法替换：重编 Assets.car 失败，没有可替换的图标 rendition（图标不在这个 .car 里）。"),
                  systemImage: "xmark.octagon.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.red.opacity(0.9))
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.red.opacity(0.12)))
        } else if snapshot.familyIconCount == 0 {
            Label(String(format: L("图标更换可能无效：主图标名「%@」在 car 里没有条目，桌面图标可能来自别处。"), "\(snapshot.iconName)"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.amber)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.amber.opacity(0.14)))
        } else if !snapshot.infoDeclaresIconName {
            Label(L("图标更换可能无效：Info.plist 未声明 CFBundleIconName，系统可能不读 .car 里的深色等外观变体（Info.plist 是签名特殊槽位，不能直接改）。"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.amber)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.amber.opacity(0.14)))
        } else if !snapshot.looseIconFiles.isEmpty {
            Label(L("包内含有其他图标 PNG，修改 .car 可能无效"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.amber)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.amber.opacity(0.14)))
        } else if snapshot.hasLayeredIcon {
            Label(L("分层液态玻璃图标：修改时会自动拍平分层，替换可能不完全生效，不保证。"),
                  systemImage: "square.3.layers.3d")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.amber)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.amber.opacity(0.14)))
        } else {
            Label(String(format: L("检测：图标可替换，car 内共 %@ 个图标条目（可替换像素条目 %@ · 深色 %@ · 着色 %@ · 备用/其他 %@），改亮色全部替换非深色条目。%@"), "\(snapshot.iconRenditionCount)", "\(snapshot.pixelIconCount)", "\(snapshot.darkRenditionCount)", "\(snapshot.tintedRenditionCount)", "\(snapshot.alternateRenditionCount)", "\(snapshot.darkSource == .provided ? L("桌面深色模式显示深色槽位，改亮色不影响深色。") : "")"),
                  systemImage: "checkmark.circle.fill")
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.mint)
                .fixedSize(horizontal: false, vertical: true)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.mint.opacity(0.12)))
        }
    }

    // MARK: Icon tiles

    private func iconTile(_ slot: AppIconSlot, snapshot: AppIconSnapshot) -> some View {
        let info = slot == .light ? snapshot.light : snapshot.dark
        return Button {
            request = IconReplaceRequest(slot: slot, snapshot: snapshot)
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .fill(Theme.controlFill)
                        .frame(width: 98, height: 98)
                    if let image = info.image {
                        Image(uiImage: image)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 78, height: 78)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                            )
                    } else {
                        VStack(spacing: 4) {
                            Image(systemName: slot == .dark ? "moon.stars" : "photo")
                                .font(.system(size: 22, weight: .light))
                            Text(slot == .dark ? L("无深色图标") : L("无图标"))
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                        }
                        .foregroundStyle(Theme.textTertiary)
                    }
                }
                VStack(spacing: 1) {
                    Text(slot.title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text(tileSubtitle(slot: slot, snapshot: snapshot))
                        .font(.system(size: 10, design: .rounded))
                        .foregroundStyle(Theme.textTertiary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Theme.controlFill.opacity(0.55))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isBusy)
        .opacity(isBusy ? 0.6 : 1)
    }

    private func tileSubtitle(slot: AppIconSlot, snapshot: AppIconSnapshot) -> String {
        switch slot {
        case .light:
            return String(format: L("点击替换 · %@"), "\(snapshot.light.sizeText)")
        case .dark:
            switch snapshot.darkSource {
            case .provided:
                return String(format: L("App 自带 · 点击替换 · %@"), "\(snapshot.dark.sizeText)")
            case .systemGenerated:
                return L("无深色图标 · 点击添加")
            }
        }
    }

    // MARK: Footer

    @ViewBuilder
    private func footer(_ snapshot: AppIconSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if libraryCopy != nil, hasPendingChanges {
                Label(L("修改尚未写进 App 包（上次直写可能失败），点「写回 App 包」重试"), systemImage: "exclamationmark.circle.fill")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.amber)
            } else if originalBackup != nil {
                Label(String(format: L("原始 %@ 已自动备份，可随时恢复"), "\(car?.name ?? ".car")"), systemImage: "checkmark.shield.fill")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.mint)
            }

            HStack(spacing: 10) {
                if originalBackup != nil {
                    Button {
                        confirmRestore = true
                    } label: {
                        Label(L("恢复原始 car"), systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(isBusy)
                }
                if libraryCopy != nil, hasPendingChanges {
                    Button {
                        confirmWrite = true
                    } label: {
                        Label(L("写回 App 包"), systemImage: "square.and.arrow.up.on.square")
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(isBusy)
                }
                Button {
                    respringNow()
                } label: {
                    Label(L("注销桌面"), systemImage: "arrow.clockwise.circle")
                }
                .buttonStyle(SecondaryGlassButtonStyle())
                .disabled(isBusy)
            }

            if snapshot.hasLayeredIcon {
                Label(L("这个 App 是 iOS 26 分层液态玻璃图标。修改时会自动拍平分层（删除 iconstack 图层），让系统改用扁平图标；恢复原始 car 可还原分层。"),
                      systemImage: "square.3.layers.3d")
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }



        }
    }

    private var busyOverlay: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(Color.black.opacity(0.45))
            VStack(spacing: 10) {
                ProgressView().tint(.white)
                Text(busyText)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            .padding(18)
        }
        .transition(.opacity)
    }

    // MARK: Actions

    private func loadSnapshot() {
        guard snapshot == nil else { return }
        isLoading = true
        let app = self.app
        var copies: [String: URL] = [:]
        for car in app.cars {
            if let doc = library.document(forCarPath: car.url.path) { copies[car.url.path] = doc.url }
        }
        let libraryCopies = copies
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppIconInspector.inspect(app: app) { libraryCopies[$0] }
            DispatchQueue.main.async {
                isLoading = false
                snapshot = result
            }
        }
    }

    /// Direct modification: edit the working copy, then immediately
    /// write it into the installed app's bundle. The writer backs up
    /// the bundle's current `.car` before overwriting it, so the
    /// original is always recoverable via 「恢复原始 car」.
    private func apply(slot: AppIconSlot, image: UIImage) {
        guard let car, let snapshot else { return }
        isBusy = true
        busyText = slot == .dark ? L("正在生成深色图标…") : L("正在生成亮色图标…")
        AppIconEditor.apply(app: app, car: car, iconName: snapshot.iconName,
                            slot: slot, image: image) { result in
            Task { @MainActor in
                switch result {
                case .success(let applied):
                    self.busyText = String(format: L("正在备份原始 car 并直接修改 %@…\n请保持 CarEdit 在前台"), "\(self.app.name)")
                    self.writeBackDirectly(applied: applied, image: image)
                case .failure(let error):
                    self.isBusy = false
                    self.alertTitle = L("修改失败")
                    self.alertMessage = error.localizedDescription
                }
            }
        }
    }

    private func writeBackDirectly(applied: AppIconEditor.ApplyResult, image: UIImage) {
        guard let origin else {
            isBusy = false
            alertTitle = L("修改未写进 App 包")
            alertMessage = L("图标已改到资料库副本，但找不到这个 App 的写回路径。请重新进入这个 App 页面再试。")
            return
        }
        let doc = applied.document
        AppBundleWriter.shared.writeBack(libraryFile: doc.url, origin: origin) { result in
            Task { @MainActor in
                switch result {
                case .success(let write):
                    self.busyText = L("正在验证 App 包内的新图标…")
                    let app = self.app
                    DispatchQueue.global(qos: .userInitiated).async {
                        // Read the bundle car directly (no library copy)
                        // and compare its icon with the chosen image.
                        var verdict = L("文件验证：未能读回 App 包图标，请注销桌面后肉眼确认。")
                        if let fresh = AppIconInspector.inspect(app: app) {
                            let bundleImage = applied.slot == .dark ? fresh.dark.image : fresh.light.image
                            if let bundleImage,
                               let diff = AppIconInspector.iconDifference(bundleImage, image) {
                                verdict = diff < 0.08
                                    ? String(format: L("文件验证：App 包 car 内已确认写入新图 ✓（这只证明文件写对了，不等于桌面已生效；注销/重启后看桌面%@）"), "\(applied.slot == .dark ? L("，深色还需桌面图标外观设为深色或自动、且系统处于深色") : "")")
                                    : String(format: L("文件验证：⚠ 写回后读到的图标与新图不一致（差异 %@%%），替换可能无效，注销后仍不变请把 App 名发我排查。"), "\(Int(diff * 100))")
                            }
                        }
                        DispatchQueue.main.async {
                            self.finishWriteBack(write: write, doc: doc,
                                                 applied: applied, image: image,
                                                 verdict: verdict)
                        }
                    }
                case .failure(let error):
                    self.isBusy = false
                    self.alertTitle = L("直接修改失败")
                    self.alertMessage = String(format: L("图标已改到资料库副本，但写进 App 包失败：%@\n\n原始 car 未被改动。可点卡片里的「写回 App 包」重试。"), "\(error.localizedDescription)")
                }
            }
        }
    }

    private func finishWriteBack(write: AppBundleWriter.WriteResult, doc: CarDocument,
                                 applied: AppIconEditor.ApplyResult, image: UIImage,
                                 verdict: String) {
        isBusy = false
        library.markWrittenBack(doc.url)
        IconCache.invalidate(bundleID: app.bundleID)
        AppIconImageProvider.invalidate(bundleID: app.bundleID)
        if var snap = snapshot {
            if applied.slot == .light {
                snap.light.image = image
            } else {
                snap.dark.image = image
                snap.dark.renditionName = snap.dark.renditionName ?? "UIAppearanceDark"
                snap.darkSource = .provided
                if snap.dark.sizeText == L("系统生成") { snap.dark.sizeText = L("自定义") }
            }
            snapshot = snap
        }
        let original = originalBackup ?? write.backup
        alertTitle = String(format: L("已直接修改 %@ 的图标"), "\(app.name)")
        alertMessage = String(format: L("%@图标已写入 %@ 个尺寸，并已写进 App 包（读回校验通过）。\n%@\n\n原始 car 已自动备份：%@\n随时可点「恢复原始 car」还原。\n\n注销桌面即可看到新图标，也可以稍后重启设备。"), "\(applied.slot == .dark ? L("深色") : L("亮色"))", "\(applied.written)", "\(verdict)", "\(original.fileName)")
        alertOffersRespring = true
    }

    private func writeBack() {
        guard let doc = libraryCopy, let origin else { return }
        isBusy = true
        busyText = String(format: L("正在写回 %@ 的 App 包…\n请保持 CarEdit 在前台"), "\(app.name)")
        AppBundleWriter.shared.writeBack(libraryFile: doc.url, origin: origin) { result in
            Task { @MainActor in
                isBusy = false
                switch result {
                case .success(let write):
                    library.markWrittenBack(doc.url)
                    IconCache.invalidate(bundleID: app.bundleID)
                    AppIconImageProvider.invalidate(bundleID: app.bundleID)
                    alertTitle = L("已写回")
                    alertMessage = String(format: L("已写入 %@ 的 %@。\n原始 car 备份：%@，可点「恢复原始 car」还原。\n\n注销桌面即可看到新图标，也可以稍后重启设备。"), "\(app.name)", "\(car?.name ?? ".car")", "\((originalBackup ?? write.backup).fileName)")
                    alertOffersRespring = true
                case .failure(let error):
                    alertTitle = L("写回失败")
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    /// Invalidate the icon cache, then relaunch SpringBoard so the home
    /// screen re-renders this app's icon from its bundle.
    private func respringNow() {
        IconCache.invalidate(bundleID: app.bundleID)
        AppIconImageProvider.invalidate(bundleID: app.bundleID)
        if let problem = Respring.now() {
            // Direct kill refused (sandbox): Facet falls back to the
            // NeoSpring WebKit respring, which needs no escape.
            respringDiagnostic = problem
            showNeoSpring = true
        }
    }

    private func restoreOriginal() {
        guard let backup = originalBackup else { return }
        let doc = libraryCopy
        isBusy = true
        busyText = L("正在恢复原始 car…")
        AppBundleWriter.shared.restore(backup: backup, currentCarPath: car?.url.path) { result in
            Task { @MainActor in
                isBusy = false
                switch result {
                case .success:
                    // Keep the library copy in step with what the app bundle holds now.
                    if let doc {
                        try? FileManager.default.removeItem(at: doc.url)
                        try? FileManager.default.copyItem(at: backup.fileURL, to: doc.url)
                        library.registerImportedFile(at: doc.url)
                        library.markWrittenBack(doc.url)
                    }
                    IconCache.invalidate(bundleID: self.app.bundleID)
                    AppIconImageProvider.invalidate(bundleID: self.app.bundleID)
                    self.snapshot = nil
                    loadSnapshot()
                    self.alertTitle = L("已恢复原始 car")
                    self.alertMessage = L("图标已还原原样。注销桌面即可看到，也可以稍后重启设备。")
                    self.alertOffersRespring = true
                case .failure(let error):
                    alertTitle = L("恢复失败")
                    alertMessage = error.localizedDescription
                }
            }
        }
    }
}

/// Sheet for picking the replacement artwork of one icon slot.
@MainActor
struct IconReplaceSheet: View {
    let slot: AppIconSlot
    let snapshot: AppIconSnapshot
    let onApply: (UIImage) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var photoItem: PhotosPickerItem?
    @State private var pickedImage: UIImage?
    @State private var notice: String?
    @State private var generating = false

    private var currentImage: UIImage? {
        slot == .light ? snapshot.light.image : snapshot.dark.image
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        previewCard
                        optionsCard
                        if let notice {
                            Text(notice)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundStyle(Theme.danger)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 30)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(String(format: L("替换%@"), "\(slot.title)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(L("取消")) { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L("应用")) {
                        guard let pickedImage else { return }
                        dismiss()
                        onApply(pickedImage)
                    }
                    .disabled(pickedImage == nil)
                }
            }
            .onChange(of: photoItem) { item in
                guard let item else { return }
                loadPicked(item)
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private var previewCard: some View {
        HStack(spacing: 14) {
            VStack(spacing: 6) {
                tile(currentImage, placeholder: L("无"))
                Text(L("当前")).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.textTertiary)
            }
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            VStack(spacing: 6) {
                tile(pickedImage, placeholder: L("新图"))
                Text(L("新图")).font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.textTertiary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private func tile(_ image: UIImage?, placeholder: String) -> some View {
        ZStack {
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Theme.controlFill)
                .frame(width: 100, height: 100)
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            } else {
                Text(placeholder)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
        }
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            PhotosPicker(selection: $photoItem, matching: .images, photoLibrary: .shared()) {
                Label(pickedImage == nil ? L("从相册选择图片") : L("换一张图片"), systemImage: "photo")
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .glassControl(cornerRadius: 23)
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)

            if slot == .dark {
                Button {
                    localDark()
                } label: {
                    Label(L("本地抠图生成深色图标"), systemImage: "scissors")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassControl(cornerRadius: 23)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }

            if slot == .dark {
                Button {
                    aiDark()
                } label: {
                    if generating {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(L("AI 生成中…"))
                        }
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassControl(cornerRadius: 23)
                        .contentShape(Capsule())
                    } else {
                        Label(L("AI 生成深色图标"), systemImage: "sparkles")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .frame(height: 46)
                            .glassControl(cornerRadius: 23)
                            .contentShape(Capsule())
                    }
                }
                .buttonStyle(.plain)
                .disabled(generating)
            }

            Text(explanation)
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .glassPanel(cornerRadius: 20)
        .cardStroke(20)
    }

    private var explanation: String {
        if slot == .dark {
            return L("本地抠图：调用系统 api，抠出浅色图标主体，贴到深灰渐变底，不联网，但有局限性，只适用简单的图标。\nAI 生成：把浅色图标发到设置里的接口重新绘制。生成后点「应用」写入深色槽位，修改前自动备份原始 car。")
        }
        return L("点「应用」后直接修改已安装 App：替换浅色图标的全部基础尺寸，修改前自动备份原始 car，可随时恢复。深色图标不受影响，建议先杀掉目标 App。")
    }

    private func loadPicked(_ item: PhotosPickerItem) {
        notice = nil
        Task { @MainActor in
            defer { photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                notice = L("无法读取所选图片")
                return
            }
            pickedImage = image
        }
    }

    /// Local matting: lift the subject out of the light icon and
    /// composite it on a deep-gray gradient.
    private func localDark() {
        notice = nil
        guard let light = snapshot.light.image,
              let dark = DarkIconComposer.compose(from: light) else {
            notice = L("抠图失败，这个图标可能没有明确主体，试试 AI 生成或相册选图")
            return
        }
        pickedImage = dark
    }

    /// AI generation through the user-configured image API (设置 tab).
    private func aiDark() {
        notice = nil
        guard let light = snapshot.light.image else {
            notice = L("读不到当前浅色图标")
            return
        }
        generating = true
        Task { @MainActor in
            defer { generating = false }
            do {
                pickedImage = try await AISettings.generateDarkIcon(from: light)
            } catch {
                notice = error.localizedDescription
            }
        }
    }
}
