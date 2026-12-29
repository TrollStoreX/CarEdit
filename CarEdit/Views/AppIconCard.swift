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
/// the replace sheet. Edits land in the library copy; 「写回 App 包」 pushes
/// the copy back with backup + ownership handling.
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

    var body: some View {
        ZStack {
            content
            if isBusy { busyOverlay }
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
        .toast($toast)
        .sheet(item: $request) { req in
            IconReplaceSheet(slot: req.slot, snapshot: req.snapshot) { image in
                apply(slot: req.slot, image: image)
            }
        }
        .alert(alertTitle, isPresented: Binding(
            get: { alertMessage != nil },
            set: { if !$0 { alertMessage = nil } }
        )) {
            Button("好", role: .cancel) { alertMessage = nil }
        } message: {
            Text(alertMessage ?? "")
        }
        .confirmationDialog(
            "写回 \(app.name) 的 App 包？",
            isPresented: $confirmWrite,
            titleVisibility: .visible
        ) {
            Button("写回 App 包") { writeBack() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("建议先杀掉 \(app.name) 的进程。写入会替换 App 包里的 \(car?.name ?? ".car") 并破坏它的资源签名；原文件会先备份，可用「还原原文件」恢复。写回后需要重启设备才能看到新图标。")
        }
        .confirmationDialog(
            "还原为备份的原文件？",
            isPresented: $confirmRestore,
            titleVisibility: .visible
        ) {
            Button("还原原文件", role: .destructive) { restoreLatest() }
            Button("取消", role: .cancel) {}
        } message: {
            if let latest = backups.first {
                Text("会用备份 \(latest.fileName) 覆盖 App 包里现在的 \(car?.name ?? ".car")，资料库副本也会恢复为原样。")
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
                Text("App 图标")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                if isLoading { ProgressView().controlSize(.small).tint(Theme.textSecondary) }
            }

            if isLoading {
                Text("正在读取图标…")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            } else if let snapshot {
                HStack(spacing: 12) {
                    iconTile(.light, snapshot: snapshot)
                    iconTile(.dark, snapshot: snapshot)
                }
                footer(snapshot)
            } else {
                Text("这个 App 的 .car 里没有找到主屏幕图标（CFBundleIconName）。")
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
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
                            Text(slot == .dark ? "无深色" : "无图标")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                        }
                        .foregroundStyle(Theme.textTertiary)
                    }
                }
                VStack(spacing: 1) {
                    Text(slot.title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text(info.exists ? "点按替换 · \(info.sizeText)"
                                     : (slot == .dark ? "点按生成深色图标" : info.sizeText))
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

    // MARK: Footer

    @ViewBuilder
    private func footer(_ snapshot: AppIconSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if libraryCopy != nil {
                if hasPendingChanges {
                    Label("资料库副本有修改，尚未写回 App 包", systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.amber)
                } else {
                    Label("已写回 App 包，重启设备后显示新图标", systemImage: "checkmark.circle.fill")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.mint)
                }
            }

            HStack(spacing: 10) {
                if libraryCopy != nil {
                    Button {
                        confirmWrite = true
                    } label: {
                        Label("写回 App 包", systemImage: "square.and.arrow.up.on.square")
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(isBusy || !hasPendingChanges)
                    .opacity(hasPendingChanges ? 1 : 0.45)
                }
                if !backups.isEmpty {
                    Button {
                        confirmRestore = true
                    } label: {
                        Label("还原原文件", systemImage: "arrow.uturn.backward")
                    }
                    .buttonStyle(SecondaryGlassButtonStyle())
                    .disabled(isBusy)
                }
            }

            Text("点图标可替换，修改先存到资料库副本；「写回 App 包」会先备份原文件、再替换 App 包里的 \(car?.name ?? ".car")，会破坏 App 资源签名，个别 App 可能自检失败。")
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(1.5)
                .fixedSize(horizontal: false, vertical: true)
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

    private func apply(slot: AppIconSlot, image: UIImage) {
        guard let car, let snapshot else { return }
        isBusy = true
        busyText = slot == .dark ? "正在写入深色图标…" : "正在写入亮色图标…"
        AppIconEditor.apply(app: app, car: car, iconName: snapshot.iconName,
                            slot: slot, image: image) { result in
            Task { @MainActor in
                isBusy = false
                switch result {
                case .success(let applied):
                    if var snap = self.snapshot {
                        if applied.slot == .light {
                            snap.light.image = image
                        } else {
                            snap.dark.image = image
                            snap.dark.renditionName = snap.dark.renditionName ?? "UIAppearanceDark"
                            if snap.dark.sizeText == "无深色图标" { snap.dark.sizeText = "已生成" }
                        }
                        self.snapshot = snap
                    }
                    toast = applied.slot == .dark
                        ? "已写入深色图标（\(applied.written) 个尺寸）"
                        : "已替换亮色图标（\(applied.written) 个尺寸）"
                case .failure(let error):
                    alertTitle = "替换失败"
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    private func writeBack() {
        guard let doc = libraryCopy, let origin else { return }
        isBusy = true
        busyText = "正在写回 \(app.name) 的 App 包…\n请保持 CarEdit 在前台"
        AppBundleWriter.shared.writeBack(libraryFile: doc.url, origin: origin) { result in
            Task { @MainActor in
                isBusy = false
                switch result {
                case .success(let write):
                    library.markWrittenBack(doc.url)
                    alertTitle = "已写回"
                    alertMessage = "已写入 \(app.name) 的 \(car?.name ?? ".car")。\n原文件已备份：\(write.backup.fileName)\n\n重启设备后才能看到新图标。"
                case .failure(let error):
                    alertTitle = "写回失败"
                    alertMessage = error.localizedDescription
                }
            }
        }
    }

    private func restoreLatest() {
        guard let backup = backups.first, let doc = libraryCopy else { return }
        isBusy = true
        busyText = "正在还原原文件…"
        AppBundleWriter.shared.restore(backup: backup) { result in
            Task { @MainActor in
                isBusy = false
                switch result {
                case .success:
                    // Keep the library copy in step with what the app bundle holds now.
                    try? FileManager.default.removeItem(at: doc.url)
                    try? FileManager.default.copyItem(at: backup.fileURL, to: doc.url)
                    library.registerImportedFile(at: doc.url)
                    library.markWrittenBack(doc.url)
                    self.snapshot = nil
                    loadSnapshot()
                    toast = "已还原 App 包原文件，资料库副本也恢复原样（重启后生效）"
                case .failure(let error):
                    alertTitle = "还原失败"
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
            .navigationTitle("替换\(slot.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("应用") {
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
                tile(currentImage, placeholder: "无")
                Text("当前").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.textTertiary)
            }
            Image(systemName: "arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            VStack(spacing: 6) {
                tile(pickedImage, placeholder: "新图")
                Text("新图").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(Theme.textTertiary)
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
                Label(pickedImage == nil ? "从相册选择图片" : "换一张图片", systemImage: "photo")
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
                    autoDark()
                } label: {
                    Label("用亮色图标自动生成深色版", systemImage: "wand.and.stars")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .frame(maxWidth: .infinity)
                        .frame(height: 46)
                        .glassControl(cornerRadius: 23)
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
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
            return "深色图标会写成这个图标的 UIAppearanceDark 变体（所有尺寸）。系统切到深色外观时自动使用它；原 .car 里没有深色图标时也能新加。"
        }
        return "亮色（默认）图标会替换这个图标的全部基础尺寸（iPhone / iPad 的 1024 等）。深色图标不受影响。"
    }

    private func loadPicked(_ item: PhotosPickerItem) {
        notice = nil
        Task { @MainActor in
            defer { photoItem = nil }
            guard let data = try? await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                notice = "无法读取所选图片"
                return
            }
            pickedImage = image
        }
    }

    private func autoDark() {
        notice = nil
        guard let light = snapshot.light.image, let cg = light.cgImage,
              let dark = AppearanceImageFactory.autoDark(from: cg) else {
            notice = "无法从亮色图标生成深色版"
            return
        }
        pickedImage = UIImage(cgImage: dark)
    }
}
