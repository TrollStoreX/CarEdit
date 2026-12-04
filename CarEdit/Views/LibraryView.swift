import SwiftUI

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore

    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var activeSheet: LibrarySheet?
    @State private var sortOrder: SortOrder = .recent
    @State private var actionTarget: CarDocument?
    @State private var actionMode: FileActionMode = .menu
    @State private var renameDraft = ""
    @State private var isImporting = false
    @State private var toast: String?

    enum FileActionMode {
        case menu, rename, delete
    }

    /// One sheet slot for the whole screen. Several sibling `.sheet` modifiers on the
    /// same view fight each other in SwiftUI, which is one reason a picker can open
    /// and then never report anything back.
    enum LibrarySheet: Identifiable {
        case importer
        case settings

        var id: String {
            switch self {
            case .importer: return "importer"
            case .settings: return "settings"
            }
        }
    }

    enum SortOrder: String, CaseIterable, Identifiable {
        case recent, name, size
        var id: String { rawValue }
        var title: String {
            switch self {
            case .recent: return "最近修改"
            case .name: return "名称"
            case .size: return "文件大小"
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
            ZStack {
                AuroraBackground()
                scrollContent
                if isImporting {
                    importingOverlay
                }
                if actionTarget != nil {
                    fileActionOverlay
                }
            }
            .animation(.easeInOut(duration: 0.18), value: actionTarget != nil)
            .navigationTitle("资源目录")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索 .car 文件")
            .navigationDestination(for: CarDocument.self) { document in
                CatalogBrowserView(document: document)
            }
            .toolbar { toolbarContent }
            .sheet(item: $activeSheet) { sheet in
                sheetContent(sheet)
            }
            .alert("提示", isPresented: Binding(
                get: { library.lastError != nil },
                set: { if !$0 { library.lastError = nil } }
            )) {
                Button("好", role: .cancel) { library.lastError = nil }
            } message: {
                Text(library.lastError ?? "")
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

        case .settings:
            SettingsView()
        }
    }

    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else {
            toast = "没有选择任何文件"
            return
        }
        isImporting = true
        // Let the picker finish dismissing before the copy work starts.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let count = library.importFiles(at: urls)
            isImporting = false
            if count > 0 {
                toast = "已导入 \(count) 个文件"
            } else if let error = library.lastError {
                toast = error
            } else {
                toast = "只能导入 .car 资源目录文件"
            }
        }
    }

    private var importingOverlay: some View {
        ZStack {
            Color.black.opacity(0.42).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.textSecondary)
                Text("正在导入…")
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(26)
            .glassPanel(cornerRadius: 22)
        }
        .transition(.opacity)
    }

    // MARK: Content

    private var filteredDocuments: [CarDocument] {
        let base = library.documents.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
        }
        switch sortOrder {
        case .recent: return base.sorted { $0.modified > $1.modified }
        case .name: return base.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case .size: return base.sorted { $0.size > $1.size }
        }
    }

    private var totalSize: Int64 {
        library.documents.reduce(0) { $0 + $1.size }
    }

    private var scrollContent: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryPanel

                if filteredDocuments.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 10) {
                        ForEach(filteredDocuments) { document in
                            documentRow(document)
                        }
                    }
                }

                footerNote
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
    }

    private var summaryPanel: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("CAR 资源工作台")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text("浏览、替换并导出 .car 资源目录")
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer(minLength: 0)
                Button {
                    activeSheet = .importer
                } label: {
                    Label("导入", systemImage: "plus")
                }
                .buttonStyle(PrimaryActionStyle())
                .fixedSize()
            }

            HStack(spacing: 0) {
                statItem(value: "\(library.documents.count)", title: "个文件")
                divider
                statItem(value: Format.bytes(totalSize), title: "总占用")
                divider
                statItem(value: "26", title: "Liquid Glass")
            }
        }
        .padding(18)
        .glassPanel(cornerRadius: 26)
        .cardStroke(26)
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

            Text("还没有 .car 文件")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)

            Text("从文件 App 导入，或用 AirDrop 发进来。\n导入后即可预览、替换图标并保存。")
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)

            Button {
                activeSheet = .importer
            } label: {
                Label("选择 .car 文件", systemImage: "folder.badge.plus")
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

    private var footerNote: some View {
        HStack(spacing: 8) {
            Image(systemName: "info.circle")
                .font(.system(size: 11, weight: .semibold))
            Text("文件保存在本机 App 内，不会上传。修改前建议先导出一份原始 .car 备份。")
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

            Button {
                openActions(for: document)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 34, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 10)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
        .onLongPressGesture(minimumDuration: 0.35) {
            openActions(for: document)
        }
    }

    // MARK: File actions (drawn in-app, no system menu)

    private var fileActionOverlay: some View {
        ZStack {
            Color.black.opacity(0.45)
                .ignoresSafeArea()
                .onTapGesture { dismissActions() }

            Group {
                if let target = actionTarget {
                    switch actionMode {
                    case .menu:
                        actionMenu(for: target)
                    case .rename:
                        renameCard(for: target)
                    case .delete:
                        deleteCard(for: target)
                    }
                }
            }
            .padding(18)
            .dialogPanel(cornerRadius: 26)
            .padding(.horizontal, 24)
            .padding(.bottom, actionMode == .rename ? 200 : 0)
        }
        .transition(.opacity)
    }

    private func actionMenu(for document: CarDocument) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                DocumentThumbnail(image: library.thumbnails[document.id], size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(document.displayName)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    Text("\(Format.bytes(document.size)) · \(Format.date(document.modified))")
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
            }

            Divider().overlay(Theme.hairline)

            actionRow("分享 / 导出 .car", symbol: "square.and.arrow.up") {
                dismissActions()
                SharePresenter.present(document.url)
            }
            actionRow("重命名", symbol: "pencil") {
                renameDraft = document.displayName
                actionMode = .rename
            }
            actionRow("复制副本", symbol: "doc.on.doc") {
                dismissActions()
                library.duplicate(document)
                toast = "已复制一份"
            }
            actionRow("删除", symbol: "trash", tint: Theme.danger) {
                actionMode = .delete
            }

            capsuleButton("取消", prominent: false) {
                dismissActions()
            }
            .padding(.top, 2)
        }
    }

    private func renameCard(for document: CarDocument) -> some View {
        VStack(spacing: 14) {
            Text("重命名")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)

            TextField("名称", text: $renameDraft)
                .textFieldStyle(.plain)
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 12)
                .frame(height: 44)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.controlFill)
                )

            HStack(spacing: 10) {
                capsuleButton("取消", prominent: false) {
                    actionMode = .menu
                }
                capsuleButton("保存", prominent: true) {
                    commitRename()
                }
            }
        }
    }

    private func deleteCard(for document: CarDocument) -> some View {
        VStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(Theme.danger.opacity(0.15))
                    .frame(width: 54, height: 54)
                Image(systemName: "trash")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Theme.danger)
            }

            Text("删除这个文件？")
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)

            Text("将从资料库移除「\(document.displayName)」，此操作无法撤销。")
                .font(.system(size: 12.5, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineSpacing(3)

            HStack(spacing: 10) {
                capsuleButton("取消", prominent: false) {
                    actionMode = .menu
                }
                capsuleButton("删除", prominent: true, tint: Theme.danger) {
                    commitDelete()
                }
            }
            .padding(.top, 2)
        }
    }

    private func actionRow(_ title: String, symbol: String, tint: Color = Theme.textPrimary, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 20)
                Text(title)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                Spacer(minLength: 0)
            }
            .foregroundStyle(tint)
            .frame(height: 42)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func capsuleButton(_ title: String, prominent: Bool, tint: Color = Theme.accent, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundStyle(prominent ? Color.white : Theme.textPrimary)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background {
                    if prominent {
                        Capsule().fill(tint)
                    } else {
                        Capsule().fill(Theme.controlFill)
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func openActions(for document: CarDocument) {
        renameDraft = document.displayName
        actionMode = .menu
        actionTarget = document
    }

    private func dismissActions() {
        actionTarget = nil
        actionMode = .menu
    }

    private func commitRename() {
        guard let target = actionTarget else { return }
        library.rename(target, to: renameDraft)
        dismissActions()
    }

    private func commitDelete() {
        guard let target = actionTarget else { return }
        library.delete(target)
        dismissActions()
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Picker("排序", selection: $sortOrder) {
                    ForEach(SortOrder.allCases) { order in
                        Label(order.title, systemImage: order.symbol).tag(order)
                    }
                }
                Divider()
                Button {
                    library.importPendingFilesIfNeeded()
                    library.refresh()
                    toast = "已刷新"
                } label: {
                    Label("刷新", systemImage: "arrow.clockwise")
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down.circle")
            }
        }
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                activeSheet = .settings
            } label: {
                Image(systemName: "gearshape")
            }
        }
    }
}
