import SwiftUI

struct LibraryView: View {
    /// 首页 shows only the installed-app icon entry, clear cache and
    /// Telegram. The imported .car library (list, empty state,
    /// search, sort, workbench) lives entirely in the 导入 tab.
    enum Mode { case home, importPage }
    var mode: Mode = .home

    @EnvironmentObject private var library: LibraryStore

    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var activeSheet: LibrarySheet?
    @State private var sortOrder: SortOrder = .recent
    @State private var renameTarget: CarDocument?
    @State private var renameText = ""
    @State private var deleteTarget: CarDocument?
    @State private var isImporting = false
    @State private var toast: String?
    @State private var confirmClearCache = false

    /// One sheet slot for the whole screen. Several sibling `.sheet` modifiers on the
    /// same view fight each other in SwiftUI, which is one reason a picker can open
    /// and then never report anything back.
    enum LibrarySheet: Identifiable {
        case importer

        var id: String { "importer" }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case recent, name, size
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recent: return L("最近修改")
            case .name: return L("名称")
            case .size: return L("文件大小")
            }
        }
        var symbol: String {
            switch self {
            case .recent: return "clock"
            case .name: return "textformat.abc"
            case .size: return "arrow.up.arrow.down"
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if mode == .importPage {
                    mainContent
                        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: L("搜索 .car 文件"))
                } else {
                    mainContent
                }
            }
            .navigationTitle(mode == .importPage ? L("导入") : L("资源目录"))
            .navigationBarTitleDisplayMode(.large)
            .navigationDestination(for: CarDocument.self) { document in
                CatalogBrowserView(document: document)
            }
            .navigationDestination(for: InstalledAppsRoute.self) { _ in
                InstalledAppsView(path: $path)
            }
            .toolbar { toolbarContent }
            .sheet(item: $activeSheet) { sheet in
                sheetContent(sheet)
            }
            .alert(L("重命名"), isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField(L("名称"), text: $renameText)
                Button(L("取消"), role: .cancel) { renameTarget = nil }
                Button(L("保存")) {
                    if let target = renameTarget { library.rename(target, to: renameText) }
                    renameTarget = nil
                }
            }
            .confirmationDialog(
                String(format: L("删除 %@？"), "\(deleteTarget?.displayName ?? "")"),
                isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button(L("删除"), role: .destructive) {
                    if let target = deleteTarget { library.delete(target) }
                    deleteTarget = nil
                }
                Button(L("取消"), role: .cancel) { deleteTarget = nil }
            } message: {
                Text(L("文件将从 App 的资料库中移除，此操作无法撤销。"))
            }
            .alert(L("提示"), isPresented: Binding(
                get: { library.lastError != nil },
                set: { if !$0 { library.lastError = nil } }
            )) {
                Button(L("好"), role: .cancel) { library.lastError = nil }
            } message: {
                Text(library.lastError ?? "")
            }
            .confirmationDialog(L("清除全部缓存？"), isPresented: $confirmClearCache,
                                titleVisibility: .visible) {
                Button(L("清除缓存（含原始备份）"), role: .destructive) { clearCache() }
                Button(L("取消"), role: .cancel) {}
            } message: {
                Text(L("将删除图标编辑的工作副本、已安装 App 的原始 car 备份、已安装目录缓存和图标缓存。手动导入的 .car 不受影响。\n\n⚠ 原始备份删掉后，已修改的 App 将无法恢复到真正的原始图标；下次修改时会把当前文件当作原始备份存档。"))
            }
            .toast($toast, symbol: "square.and.arrow.down.fill", tint: Theme.mint)
            .onOpenURL { url in
                library.receive(url)
                if let error = library.lastError { toast = error }
            }
            .onAppear {
                library.importPendingFilesIfNeeded()
                library.refresh()
                if let notice = library.inboxNotice {
                    toast = notice
                    library.inboxNotice = nil
                }
            }
            .onChange(of: library.inboxNotice) { notice in
                guard let notice else { return }
                toast = notice
                library.inboxNotice = nil
            }
        }
    }

    // MARK: Sheets

    @ViewBuilder
    private func sheetContent(_ sheet: LibrarySheet) -> some View {
        switch sheet {
        case .importer:
            DocumentPicker(allowedExtensions: ["car"]) { urls in
                activeSheet = nil
                handlePickedFiles(urls)
            } onCancel: {
                activeSheet = nil
            }
            .ignoresSafeArea()
        }
    }

    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else {
            toast = L("没有选择任何文件")
            return
        }
        isImporting = true
        // Let the picker finish dismissing before the copy work starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let count = library.importFiles(at: urls)
            isImporting = false
            if count > 0 {
                toast = String(format: L("已导入 %@ 个文件"), "\(count)")
            } else if let error = library.lastError {
                toast = error
            } else {
                toast = L("只能导入 .car 资源目录文件")
            }
        }
    }

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在导入…"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(26)
            .glassPanel(cornerRadius: 22)
        }
        .transition(.opacity)
    }

    // MARK: Content

    /// Working copies copied out of installed apps for icon editing are
    /// internal scratch files — they must not clutter the home list
    /// every time an icon is replaced. Only manually imported .car
    /// files show here; app copies stay reachable from the app page.
    private var visibleDocuments: [CarDocument] {
        library.documents.filter { library.origin(for: $0) == nil }
    }

    private var filteredDocuments: [CarDocument] {
        let base = visibleDocuments.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }
        switch sortOrder {
        case .recent: return base.sorted { $0.modified > $1.modified }
        case .name: return base.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size: return base.sorted { $0.size > $1.size }
        }
    }

    private var totalSize: Int64 {
        visibleDocuments.reduce(0) { $0 + $1.size }
    }

    private var mainContent: some View {
        ZStack {
            AuroraBackground()
            scrollContent
            if isImporting {
                importingOverlay
            }
        }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                if mode == .importPage {
                    workbenchPanel

                    if filteredDocuments.isEmpty {
                    } else {
                        VStack(spacing: 10) {
                            ForEach(filteredDocuments) { document in
                                documentRow(document)
                            }
                        }
                    }

                } else {
                    installedAppsEntry

                    footerNote

                    clearCacheEntry

                    telegramEntry
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private var workbenchPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("CAR 资源工作台"))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L("浏览、替换并导出 .car 资源目录"))
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Button {
                    activeSheet = .importer
                } label: {
                    Label(L("导入"), systemImage: "plus")
                }
                .buttonStyle(PrimaryActionStyle())
                .fixedSize()
            }

            HStack(spacing: 0) {
                statItem(value: "\(visibleDocuments.count)", title: L("个文件"))
                divider
                statItem(value: Format.bytes(totalSize), title: L("总占用"))
                divider
                statItem(value: "26", title: "Liquid Glass")
            }
        }
        .padding(18)
        .glassPanel(cornerRadius: 26)
        .cardStroke(26)
    }

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("导入方式"), systemImage: "square.and.arrow.down")
            Text(L("点上方「导入」从文件 App 选择 .car 文件；也可以在其他 App 里把 .car 分享到 CarEdit，或把文件放进 CarEdit 的 Documents 文件夹。导入的 .car 只在导入页面显示。"))
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    /// 修改已安装应用图标 is hard-gated to iOS 27.0–27.2.1 (the
    /// Terminus engine's supported range). On any other system the
    /// entry is greyed out and tapping it only explains the limit —
    /// the installed-apps page is never entered.
    private var installedAppsEntry: some View {
        Group {
            if TerminusSession.osSupported {
                NavigationLink(value: InstalledAppsRoute()) {
                    installedAppsEntryLabel
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    let v = ProcessInfo.processInfo.operatingSystemVersion
                    toast = String(format: L("仅 iOS 27.0 - 27.2.1 可用，当前系统 iOS %@.%@.%@"), "\(v.majorVersion)", "\(v.minorVersion)", "\(v.patchVersion)")
                } label: {
                    installedAppsEntryLabel
                }
                .buttonStyle(.plain)
                .opacity(0.55)
            }
        }
    }

    private var installedAppsEntryLabel: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Theme.accent.opacity(0.18))
                    .frame(width: 52, height: 52)
                Image(systemName: "app.badge")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(L("修改已安装应用图标"))
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(L("直接读取修改应用 .car 包内的资源目录（iOS 27.0 - iOS 27.2.1）"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 4)
            Image(systemName: TerminusSession.osSupported ? "chevron.right" : "lock.fill")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
        .contentShape(Rectangle())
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
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Theme.accent.opacity(0.20))
                    .frame(width: 88, height: 88)
                Image(systemName: "square.stack.3d.up")
                    .font(.system(size: 34, weight: .regular))
                    .foregroundStyle(Theme.textPrimary)
            }
            .padding(.top, 8)

            Text(L("还没有 .car 文件"))
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)

            Text(L("从文件 App 导入，或用 AirDrop 发进来。\n导入后即可预览、替换图标并保存。"))
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)

            Button {
                activeSheet = .importer
            } label: {
                Label(L("选择 .car 文件"), systemImage: "folder.badge.plus")
            }
            .buttonStyle(PrimaryActionStyle())
            .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 34)
        .padding(.horizontal, 18)
        .glassPanel(cornerRadius: 26)
        .cardStroke(26)
    }

    private var clearCacheEntry: some View {
        Button {
            confirmClearCache = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "trash")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.amber)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Theme.amber.opacity(0.14)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("清除缓存"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text(L("工作副本 · 原始 car 备份 · 目录与图标缓存"))
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(cornerRadius: 20)
        }
        .buttonStyle(.plain)
    }

    private func clearCache() {
        let copies = library.clearWorkingCopies()
        let backups = AppBundleWriter.shared.clearAllBackups()
        InstalledAppsCache.shared.clear()
        AppIconImageProvider.clearAll()
        let freed = Format.bytes(copies.bytes + backups.bytes)
        toast = String(format: L("已清除缓存：工作副本 %@ 个、原始备份 %@ 个，释放 %@"), "\(copies.count)", "\(backups.count)", "\(freed)")
    }

    private var telegramEntry: some View {
        Link(destination: URL(string: "https://t.me/iOS_TrollStore")!) {
            HStack(spacing: 12) {
                Image("TelegramIcon")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 42, height: 42)
                    .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("Telegram 巨魔商店频道"))
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text("t.me/iOS_TrollStore")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(cornerRadius: 20)
        }
        .buttonStyle(.plain)
    }

    private var footerNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
            Text(L("文件保存在本机 App 内，不会上传。修改前建议先导出一份原始 .car 备份。"))
                .font(.system(size: 11, design: .rounded))
                .lineSpacing(2)
        }
        .foregroundStyle(Theme.textTertiary)
        .padding(.top, 6)
        .padding(.horizontal, 6)
    }

    // MARK: Row

    private func documentRow(_ document: CarDocument) -> some View {
        HStack(spacing: 4) {
            NavigationLink(value: document) {
                HStack(spacing: 13) {
                    DocumentThumbnail(image: library.thumbnails[document.id])
                    VStack(alignment: .leading, spacing: 4) {
                        Text(document.displayName)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            MetaLabel(text: Format.bytes(document.size))
                            Circle().fill(Theme.textTertiary).frame(width: 2.5, height: 2.5)
                            MetaLabel(text: Format.date(document.modified))
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                rowMenu(for: document)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
        }
        .padding(.vertical, 10)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
        .contextMenu { rowMenu(for: document) }
    }

    @ViewBuilder
    private func rowMenu(for document: CarDocument) -> some View {
        Button {
            SharePresenter.present(document.url)
        } label: {
            Label(L("分享 / 导出 .car"), systemImage: "square.and.arrow.up")
        }

        Button {
            renameTarget = document
            renameText = document.displayName
        } label: {
            Label(L("重命名"), systemImage: "pencil")
        }

        Button {
            library.duplicate(document)
            toast = L("已复制一份")
        } label: {
            Label(L("复制副本"), systemImage: "doc.on.doc")
        }

        Divider()

        Button(role: .destructive) {
            deleteTarget = document
        } label: {
            Label(L("删除"), systemImage: "trash")
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        if mode == .importPage {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Picker(L("排序"), selection: $sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Label(order.title, systemImage: order.symbol).tag(order)
                    }
                }
                Divider()
                Button {
                    library.importPendingFilesIfNeeded()
                    library.refresh()
                    toast = L("已刷新")
                } label: {
                    Label(L("刷新"), systemImage: "arrow.clockwise")
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down.circle")
            }
        }
        }
    }
}
