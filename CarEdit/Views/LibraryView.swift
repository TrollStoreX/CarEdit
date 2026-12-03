import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @EnvironmentObject private var library: LibraryStore

    @State private var path = NavigationPath()
    @State private var query = ""
    @State private var showImporter = false
    @State private var showSettings = false
    @State private var sortOrder: SortOrder = .recent
    @State private var renameTarget: CarDocument?
    @State private var renameText = ""
    @State private var deleteTarget: CarDocument?
    @State private var shareItem: ShareItem?
    @State private var toast: String?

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
            }
            .navigationTitle("资源目录")
            .navigationBarTitleDisplayMode(.large)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索 .car 文件")
            .navigationDestination(for: CarDocument.self) { document in
                CatalogBrowserView(document: document)
            }
            .toolbar { toolbarContent }
            .fileImporter(
                isPresented: $showImporter,
                allowedContentTypes: [.data],
                allowsMultipleSelection: true
            ) { result in
                switch result {
                case .success(let urls):
                    library.importFiles(at: urls)
                    if let error = library.lastError { present(error: error) }
                    else if !urls.isEmpty { toast = "已导入 \(urls.count) 个文件" }
                case .failure(let error):
                    present(error: error.localizedDescription)
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $shareItem) { item in
                ShareSheet(item: item)
            }
            .alert("重命名", isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )) {
                TextField("名称", text: $renameText)
                Button("取消", role: .cancel) { renameTarget = nil }
                Button("保存") {
                    if let target = renameTarget { library.rename(target, to: renameText) }
                    renameTarget = nil
                }
            }
            .confirmationDialog(
                "删除 \(deleteTarget?.displayName ?? "")？",
                isPresented: Binding(get: { deleteTarget != nil }, set: { if !$0 { deleteTarget = nil } }),
                titleVisibility: .visible
            ) {
                Button("删除", role: .destructive) {
                    if let target = deleteTarget { library.delete(target) }
                    deleteTarget = nil
                }
                Button("取消", role: .cancel) { deleteTarget = nil }
            } message: {
                Text("文件将从 App 的资料库中移除，此操作无法撤销。")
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
                if let document = library.adoptFile(at: url) {
                    toast = "已导入 \(document.name)"
                    path.append(document)
                }
            }
            .onAppear { library.refresh() }
        }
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
                        .foregroundStyle(.white)
                    Text("浏览、替换并导出 .car 资源目录")
                        .font(.system(size: 13, weight: .regular, design: .rounded))
                        .foregroundStyle(.white.opacity(0.6))
                }
                Spacer(minLength: 0)
                Button {
                    showImporter = true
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
            .fill(Color.white.opacity(0.12))
            .frame(width: 1, height: 26)
            .padding(.horizontal, 14)
    }

    private func statItem(value: String, title: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(title)
                .font(.system(size: 11, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.45))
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
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.top, 8)

            Text("还没有 .car 文件")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)

            Text("从文件 App 导入，或用 AirDrop 发进来。\n导入后即可预览、替换图标并保存。")
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(.white.opacity(0.55))
                .lineSpacing(3)

            Button {
                showImporter = true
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
        .foregroundStyle(.white.opacity(0.38))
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
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                        HStack(spacing: 6) {
                            MetaLabel(text: Format.bytes(document.size))
                            Circle().fill(Color.white.opacity(0.25)).frame(width: 2.5, height: 2.5)
                            MetaLabel(text: Format.date(document.modified))
                        }
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white.opacity(0.3))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                rowMenu(for: document)
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.55))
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
            shareItem = ShareItem(url: document.url)
        } label: {
            Label("分享 / 导出 .car", systemImage: "square.and.arrow.up")
        }

        Button {
            renameTarget = document
            renameText = document.displayName
        } label: {
            Label("重命名", systemImage: "pencil")
        }

        Button {
            library.duplicate(document)
            toast = "已复制一份"
        } label: {
            Label("复制副本", systemImage: "doc.on.doc")
        }

        Divider()

        Button(role: .destructive) {
            deleteTarget = document
        } label: {
            Label("删除", systemImage: "trash")
        }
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
                showSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
        }
    }

    private func present(error: String) {
        toast = error
    }
}
