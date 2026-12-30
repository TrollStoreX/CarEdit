import SwiftUI

/// Lists the `.car` files shipped inside one installed app bundle. Tapping one
/// copies it into the CarEdit library and opens it in the normal editor.
@MainActor
struct AppCarsView: View {
    let app: InstalledApp
    @Binding var path: NavigationPath
    @EnvironmentObject private var library: LibraryStore

    @State private var cars: [AppCarFile]
    @State private var query = ""
    @State private var isRefreshing = false
    @State private var importingID: String?
    @State private var importedIDs: Set<String> = []
    @State private var errorText: String?
    @State private var toast: String?

    init(app: InstalledApp, path: Binding<NavigationPath>) {
        self.app = app
        self._path = path
        self._cars = State(initialValue: app.cars)
    }

    var body: some View {
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(spacing: 14) {
                    headerCard
                    AppIconCard(app: app, library: library)
                    readOnlyBanner
                    if let errorText {
                        errorBanner(errorText)
                    }
                    carList
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
        }
        .navigationTitle(app.name)
        .toast($toast)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                // Explicit refresh only: entering this page (or coming
                // back from the editor) never rescans the bundle.
                Button {
                    refreshCars()
                } label: {
                    if isRefreshing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                }
                .disabled(isRefreshing)
                .accessibilityLabel(L("刷新 .car 列表"))
            }
        }
    }

    // MARK: Header

    private var headerCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                AppIconBadge(app: app)
                VStack(alignment: .leading, spacing: 3) {
                    Text(app.name)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(app.bundleID.isEmpty ? L("未知 Bundle ID") : app.bundleID)
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                        .textSelection(.enabled)
                    if !app.version.isEmpty {
                        MetaLabel(text: String(format: L("版本 %@%@"), "\(app.version)", "\(app.build.isEmpty ? "" : " (\(app.build))")"))
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 0) {
                statItem(value: Format.bytes(cars.reduce(0) { $0 + $1.size }), title: L("总大小"))
                divider
                statItem(value: app.version.isEmpty ? "—" : app.version, title: L("版本"))
            }

            Text(app.bundleURL.path)
                .font(.system(size: 10, design: .monospaced))
                .foregroundStyle(Theme.textTertiary)
                .lineLimit(2)
                .textSelection(.enabled)
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
    }

    private var divider: some View {
        Rectangle()
            .fill(Theme.hairline)
            .frame(width: 1, height: 26)
            .padding(.horizontal, 14)
    }

    private func statItem(value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 16, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var readOnlyBanner: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "eye")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .padding(.top, 1)
            Text(L("在上方图标卡片里选图会直接修改 App 包内的图标，并自动备份原始 .car，可随时恢复。点按下方 .car 是复制到资料库打开编辑，改完需手动写回。"))
                .font(.system(size: 11.5, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(1.5)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.accent.opacity(0.10)))
    }

    private func errorBanner(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Theme.danger)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(1.5)
            Spacer(minLength: 0)
            Button {
                errorText = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.danger.opacity(0.12)))
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField(L("搜索 .car 文件名或目录"), text: $query)
                .font(.system(size: 14, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button {
                    query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .frame(height: 42)
        .glassPanel(cornerRadius: 21)
        .cardStroke(21)
    }

    private var filteredCars: [AppCarFile] {
        guard !query.isEmpty else { return cars }
        return cars.filter {
            $0.relativePath.localizedCaseInsensitiveContains(query)
                || $0.location.localizedCaseInsensitiveContains(query)
        }
    }

    @ViewBuilder
    private var carList: some View {
        if filteredCars.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(Theme.textTertiary)
                Text(query.isEmpty ? L("这个 App 里没有 .car 文件") : L("没有匹配的 .car"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .glassPanel(cornerRadius: 22)
        } else {
            LazyVStack(spacing: 10) {
                ForEach(filteredCars) { car in
                    carRow(car)
                }
            }
        }
    }

    private func carRow(_ car: AppCarFile) -> some View {
        Button {
            importCar(car)
        } label: {
            HStack(spacing: 13) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.accent.opacity(0.16))
                        .frame(width: 40, height: 40)
                    Image(systemName: "square.stack.3d.up.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Theme.accent)
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(car.name)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text(car.location)
                        .font(.system(size: 11, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        MetaLabel(text: Format.bytes(car.size))
                        Circle().fill(Theme.textTertiary).frame(width: 2.5, height: 2.5)
                        MetaLabel(text: Format.date(car.modified))
                    }
                }
                Spacer(minLength: 4)
                trailingStatus(car)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 12)
            .glassPanel(cornerRadius: 22)
            .cardStroke(22)
            .contentShape(Rectangle())
            .opacity(importingID != nil && importingID != car.id ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .disabled(importingID != nil)
        .contextMenu {
            Button {
                shareCar(car)
            } label: {
                Label(L("分享到其他软件"), systemImage: "square.and.arrow.up")
            }
            Button {
                exportToWorkbench(car)
            } label: {
                Label(L("导出到工作台"), systemImage: "tray.and.arrow.down")
            }
        }
    }

    /// Long-press export: copy the bundle .car into Exports and open the
    /// system share sheet so it can go to Files / other apps.
    private func shareCar(_ car: AppCarFile) {
        let preferred = Self.importName(app: app, car: car)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                AppPaths.createDirectoriesIfNeeded()
                let destination = LibraryStore.uniqueDestination(for: preferred, in: AppPaths.exports)
                try FileManager.default.copyItem(at: car.url, to: destination)
                DispatchQueue.main.async { SharePresenter.present(destination) }
            } catch {
                DispatchQueue.main.async {
                    errorText = String(format: L("导出失败：%@"), "\(error.localizedDescription)")
                }
            }
        }
    }

    /// Long-press export to the workbench: a manual-import copy (no origin),
    /// so it shows in the 导入 tab list like an imported .car.
    private func exportToWorkbench(_ car: AppCarFile) {
        let preferred = Self.importName(app: app, car: car)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let destination = try LibraryStore.copyCarFromApp(car.url, preferredName: preferred)
                DispatchQueue.main.async {
                    if library.registerImportedFile(at: destination) != nil {
                        toast = String(format: L("已导出到工作台：%@"), "\(destination.lastPathComponent)")
                    } else {
                        errorText = String(format: L("已复制，但无法登记这个文件：%@"), "\(destination.lastPathComponent)")
                    }
                }
            } catch {
                DispatchQueue.main.async {
                    errorText = String(format: L("导出失败：%@"), "\(error.localizedDescription)")
                }
            }
        }
    }

    @ViewBuilder
    private func trailingStatus(_ car: AppCarFile) -> some View {
        if importingID == car.id {
            HStack(spacing: 6) {
                ProgressView().controlSize(.small).tint(Theme.textSecondary)
                Text(L("复制中"))
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
        } else if importedIDs.contains(car.id) {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.mint)
                Text(L("已复制"))
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.mint)
            }
        } else {
            HStack(spacing: 5) {
                Text(L("复制并打开"))
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .bold))
            }
            .foregroundStyle(Theme.accent)
        }
    }

    // MARK: Actions

    /// Manual refresh (toolbar button) — the only path that re-lists
    /// this app's bundle.
    private func refreshCars() {
        guard !isRefreshing else { return }
        isRefreshing = true
        InstalledAppsCache.shared.refreshCars(for: app) { fresh in
            isRefreshing = false
            cars = fresh
        }
    }

    private func importCar(_ car: AppCarFile) {
        guard importingID == nil else { return }
        // Reuse the existing working copy instead of piling up duplicates
        // ("微信-Assets 2.car", "3.car", ...) that the icon card and the
        // browser then disagree about. Delete it in the library to start
        // over from the app bundle.
        if let existing = library.document(forCarPath: car.url.path) {
            importedIDs.insert(car.id)
            path.append(existing)
            return
        }
        importingID = car.id
        errorText = nil
        let preferred = Self.importName(app: app, car: car)

        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let destination = try LibraryStore.copyCarFromApp(car.url, preferredName: preferred)
                DispatchQueue.main.async {
                    importingID = nil
                    guard let document = library.registerImportedFile(at: destination) else {
                        errorText = String(format: L("已复制到资料库，但无法登记这个文件：%@"), "\(destination.lastPathComponent)")
                        return
                    }
                    library.setOrigin(AppCarOrigin(
                        appName: app.name, bundleID: app.bundleID,
                        bundlePath: app.bundleURL.path, carPath: car.url.path,
                        importedAt: Date(), lastWrittenAt: nil
                    ), for: document.url)
                    importedIDs.insert(car.id)
                    path.append(document)
                }
            } catch {
                DispatchQueue.main.async {
                    importingID = nil
                    errorText = String(format: L("复制失败：%@"), "\(error.localizedDescription)")
                }
            }
        }
    }

    /// "微信-Assets.car", or "微信-Share.appex-Assets.car" for nested bundles.
    static func importName(app: InstalledApp, car: AppCarFile) -> String {
        InstalledAppsScanner.libraryFileName(for: app, car: car)
    }
}
