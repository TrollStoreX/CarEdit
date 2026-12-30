import SwiftUI
import UIKit
import AssetCatalogKit

struct RenditionSelection: Identifiable {
    let id = UUID()
    let rendition: Rendition
}

struct CatalogBrowserView: View {
    let document: CarDocument
    @EnvironmentObject private var library: LibraryStore

    @State private var catalog: AssetCatalog?
    @State private var sections: [CatalogSection] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var query = ""
    @State private var selectedType: RenditionType?
    @State private var layout: LayoutMode = .grid
    @State private var activeSheet: BrowserSheet?
    @State private var loadedModification: Date?
    @State private var needsReload = false
    @State private var isExporting = false
    @State private var toast: String?
    @State private var confirmWriteBack = false
    @State private var isWritingBack = false
    @State private var writeAlert: String?

    // Long-press scrubber: the native indicator is visual only in SwiftUI.
    @State private var isScrubbing = false
    @State private var scrubIndex = 0
    @State private var scrubSection = ""
    @State private var scrubSymbol = "square.grid.2x2"
    @State private var lastScrollStamp = Date.distantPast
    private static let scrubHaptic = UIImpactFeedbackGenerator(style: .soft)

    enum LayoutMode {
        case grid, list
    }

    enum BrowserSheet: Identifiable {
        case rendition(RenditionSelection)

        var id: String {
            switch self {
            case .rendition(let selection): return "rendition-\(selection.id.uuidString)"
            }
        }
    }

    var body: some View {
        ZStack {
            AuroraBackground()
            content
        }
        .navigationTitle(document.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbarContent }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .automatic), prompt: L("搜索资源名称"))
        .sheet(item: $activeSheet, onDismiss: { reloadIfChanged() }) { sheet in
            switch sheet {
            case .rendition(let selection):
                if let catalog {
                    RenditionDetailView(
                        rendition: selection.rendition,
                        catalog: catalog,
                        fileURL: document.url,
                        onChanged: { needsReload = true }
                    )
                }
            }
        }
        .toast($toast)
        .confirmationDialog(L("写回 App 包？"), isPresented: $confirmWriteBack, titleVisibility: .visible) {
            Button(L("写回 App 包")) { writeBackToApp() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("会用这份资料库副本替换 App 包里的原 .car，并破坏它的资源签名；原文件会先备份，可在「已安装 App」页的图标卡片里用「恢复原始 car」恢复。写回后需要重启设备生效。"))
        }
        .alert(L("写回 App 包"), isPresented: Binding(
            get: { writeAlert != nil },
            set: { if !$0 { writeAlert = nil } }
        )) {
            Button(L("好"), role: .cancel) { writeAlert = nil }
        } message: {
            Text(writeAlert ?? "")
        }
        .overlay {
            if isWritingBack { writingBackOverlay }
        }
        .onAppear { if catalog == nil { load() } }
    }

    private var writingBackOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在写回 App 包…\n请保持 CarEdit 在前台"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
            }
            .padding(26)
            .glassPanel(cornerRadius: 22)
        }
    }

    private func writeBackToApp() {
        guard let origin = library.origin(for: document) else { return }
        isWritingBack = true
        AppBundleWriter.shared.writeBack(libraryFile: document.url, origin: origin) { result in
            Task { @MainActor in
                isWritingBack = false
                switch result {
                case .success(let write):
                    library.markWrittenBack(document.url)
                    IconCache.invalidate(bundleID: origin.bundleID)
                    AppIconImageProvider.invalidate(bundleID: origin.bundleID)
                    writeAlert = String(format: L("已写回 %@ 的 App 包。\n原文件已备份：%@\n\n重启设备后生效。"), "\(origin.appName)", "\(write.backup.fileName)")
                case .failure(let error):
                    writeAlert = String(format: L("写回失败：%@"), "\(error.localizedDescription)")
                }
            }
        }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        if isLoading {
            loadingView
        } else if let loadError {
            errorView(loadError)
        } else {
            browserContent
        }
    }

    private var loadingView: some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(Theme.textSecondary)
            Text(L("正在解析资源目录…"))
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
    }

    private func errorView(_ message: String) -> some View {
        VStack(spacing: 14) {
            Image(systemName: "exclamationmark.triangle")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(Theme.amber)
            Text(L("无法读取这个 .car"))
                .font(.system(size: 18, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text(message)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button(L("重试")) { load() }
                .buttonStyle(PrimaryActionStyle())
        }
    }

    private var browserContent: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(spacing: 14) {
                filterBar
                if filteredSections.isEmpty {
                    noResults
                } else {
                    LazyVStack(spacing: 14) {
                        ForEach(filteredSections, id: \.type) { section in
                            Section {
                                sectionBody(section)
                            } header: {
                                sectionHeader(section)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
            .padding(.top, 4)
        }
        // Native indicator fades in while scrolling; the right-edge handle adds the
        // long-press-and-drag behaviour SwiftUI's ScrollView does not provide.
        .scrollIndicators(.automatic)
        .overlay(alignment: .trailing) {
            scrubHandle(proxy: proxy)
        }
        .overlay(alignment: .topTrailing) {
            scrubBubble
        }
        .overlay(alignment: .bottom) {
            bottomBar
        }
        .overlay {
            if isExporting {
                exportingOverlay
            }
        }
        }
    }

    private var filteredSections: [CatalogSection] {
        sections.compactMap { section in
            guard selectedType == nil || section.type == selectedType else { return nil }
            // AppIcon entries first in every section (front row), the
            // rest alphabetical — the icon is what people open a .car for.
            let items = section.items.filter { $0.matches(query) }.sorted { lhs, rhs in
                let l = Self.isAppIcon(lhs), r = Self.isAppIcon(rhs)
                if l != r { return l }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
            return items.isEmpty ? nil : CatalogSection(type: section.type, items: items)
        }
        // Icon section ahead of images/colors/etc.
        .sorted { lhs, rhs in
            (lhs.type == .icon) && (rhs.type != .icon)
        }
    }

    private static func isAppIcon(_ rendition: Rendition) -> Bool {
        rendition.assetName.lowercased().hasPrefix("appicon")
            || rendition.name.lowercased().hasPrefix("appicon")
    }

    // MARK: Filter bar

    private var filterBar: some View {
        VStack(alignment: .leading, spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.22)) { selectedType = nil }
                    } label: {
                        ChipLabel(text: L("全部"), systemImage: "square.grid.2x2", isSelected: selectedType == nil)
                    }
                    .buttonStyle(.plain)

                    ForEach(sections, id: \.type) { section in
                        Button {
                            withAnimation(.easeInOut(duration: 0.22)) {
                                selectedType = (selectedType == section.type) ? nil : section.type
                            }
                        } label: {
                            ChipLabel(
                                text: "\(section.type.title) \(section.items.count)",
                                systemImage: section.type.symbolName,
                                isSelected: selectedType == section.type
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
    }

    // MARK: Sections

    private func sectionHeader(_ section: CatalogSection) -> some View {
        HStack(spacing: 8) {
            Image(systemName: section.type.symbolName)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.accent)
            Text(section.type.title)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text("\(section.items.count)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.controlFill))
            Spacer()
        }
        .padding(.top, 10)
        .padding(.bottom, 2)
        .padding(.horizontal, 2)
    }

    @ViewBuilder
    private func sectionBody(_ section: CatalogSection) -> some View {
        if layout == .grid {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 104, maximum: 160), spacing: 10)],
                spacing: 10
            ) {
                ForEach(section.items, id: \.identity) { rendition in
                    renditionCell(rendition)
                }
            }
            .padding(.top, 2)
        } else {
            VStack(spacing: 8) {
                ForEach(section.items, id: \.identity) { rendition in
                    renditionRow(rendition)
                }
            }
            .padding(.top, 2)
        }
    }

    private func renditionCell(_ rendition: Rendition) -> some View {
        Button {
            activeSheet = .rendition(RenditionSelection(rendition: rendition))
        } label: {
            VStack(spacing: 7) {
                ZStack {
                    Checkerboard(square: 8)
                    RenditionThumbnail(rendition: rendition, maxPixel: 320)
                        .padding(8)
                }
                .frame(height: 92)
                .frame(maxWidth: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Theme.cardStroke, lineWidth: 0.7)
                )

                Text(rendition.name)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)

                Text(rendition.type == .color ? L("颜色") : rendition.scaleDescription)
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(8)
            .background(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .fill(Theme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 19, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu { contextMenu(for: rendition) }
        .id(rendition.identity)
    }

    private func renditionRow(_ rendition: Rendition) -> some View {
        Button {
            activeSheet = .rendition(RenditionSelection(rendition: rendition))
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    Checkerboard(square: 6)
                    RenditionThumbnail(rendition: rendition, maxPixel: 160)
                        .padding(4)
                }
                .frame(width: 46, height: 46)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Theme.cardStroke, lineWidth: 0.6)
                )

                VStack(alignment: .leading, spacing: 3) {
                    Text(rendition.name)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    MetaLabel(text: "\(rendition.type.title) · \(rendition.scaleDescription) · \(Format.bytes(rendition.byteSize))")
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(Theme.cardFill)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(Theme.cardStroke, lineWidth: 0.7)
            )
            .contentShape(RoundedRectangle(cornerRadius: 17, style: .continuous))
        }
        .buttonStyle(.plain)
        .contextMenu { contextMenu(for: rendition) }
        .id(rendition.identity)
    }

    private var noResults: some View {
        VStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(Theme.textTertiary)
            Text(L("没有匹配的资源"))
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 50)
    }

    // MARK: Bottom bar

    private var bottomBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: L("%@ 个资源"), "\(sections.reduce(0) { $0 + $1.items.count })"))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(Format.bytes(document.size))
                    .font(.system(size: 10, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
            Spacer()
            Button {
                exportAll()
            } label: {
                Label(L("导出图片"), systemImage: "square.and.arrow.down")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .glassControl(cornerRadius: 19)
                    .foregroundStyle(Theme.textPrimary)
            }
            .buttonStyle(.plain)

            Button {
                SharePresenter.present(document.url)
            } label: {
                Label(L("分享"), systemImage: "square.and.arrow.up")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 14)
                    .frame(height: 38)
                    .background(Theme.accentGradient, in: Capsule())
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
    }

    private var exportingOverlay: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
            VStack(spacing: 12) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在导出图片…"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(26)
            .glassPanel(cornerRadius: 22)
        }
        .transition(.opacity)
    }

    // MARK: Long-press scrubber

    private var scrubItems: [Rendition] {
        filteredSections.flatMap(\.items)
    }

    private func scrubHandle(proxy: ScrollViewProxy) -> some View {
        GeometryReader { geo in
            let height = max(geo.size.height, 1)
            let items = scrubItems
            let thumbHeight: CGFloat = 56
            let progress = items.count > 1
                ? CGFloat(min(max(scrubIndex, 0), items.count - 1)) / CGFloat(items.count - 1)
                : 0

            ZStack(alignment: .top) {
                Color.clear
                if isScrubbing {
                    Capsule()
                        .fill(Theme.textSecondary.opacity(0.55))
                        .frame(width: 4, height: thumbHeight)
                        .offset(y: progress * max(0, height - thumbHeight))
                        .shadow(color: .black.opacity(0.15), radius: 3)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                LongPressGesture(minimumDuration: 0.22)
                    .sequenced(before: DragGesture(minimumDistance: 0))
                    .onChanged { value in
                        switch value {
                        case .first(true):
                            beginScrubIfNeeded()
                        case .second(true, let drag):
                            beginScrubIfNeeded()
                            if let drag {
                                scrub(to: min(max(drag.location.y / height, 0), 1), proxy: proxy)
                            }
                        default:
                            break
                        }
                    }
                    .onEnded { _ in
                        isScrubbing = false
                    }
            )
        }
        .frame(width: 24)
        .padding(.top, 8)
        .padding(.bottom, 96)
        .opacity(scrubItems.count > 12 ? 1 : 0)
        .allowsHitTesting(scrubItems.count > 12)
    }

    @ViewBuilder
    private var scrubBubble: some View {
        if isScrubbing, !scrubItems.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: scrubSymbol)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Theme.accent)
                Text("\(scrubSection) · \(scrubIndex + 1) / \(scrubItems.count)")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .dialogPanel(cornerRadius: 14)
            .padding(.trailing, 38)
            .padding(.top, 6)
            .transition(.opacity)
            .allowsHitTesting(false)
        }
    }

    private func beginScrubIfNeeded() {
        guard !isScrubbing else { return }
        isScrubbing = true
        Self.scrubHaptic.prepare()
    }

    private func scrub(to fraction: CGFloat, proxy: ScrollViewProxy) {
        let items = scrubItems
        guard !items.isEmpty else { return }
        let count = items.count
        let index = min(count - 1, max(0, Int((fraction * CGFloat(count - 1)).rounded())))
        scrubIndex = index

        var offset = 0
        var title = items[index].type.title
        var symbol = items[index].type.symbolName
        for section in filteredSections {
            if index < offset + section.items.count {
                title = section.type.title
                symbol = section.type.symbolName
                break
            }
            offset += section.items.count
        }
        if title != scrubSection {
            scrubSection = title
            scrubSymbol = symbol
            Self.scrubHaptic.impactOccurred(intensity: 0.55)
        }

        let now = Date()
        if now.timeIntervalSince(lastScrollStamp) >= 0.055 {
            lastScrollStamp = now
            proxy.scrollTo(items[index].identity, anchor: .center)
        }
    }

    // MARK: Actions

    private func load() {
        isLoading = true
        loadError = nil
        CatalogService.shared.load(document.url) { result in
            isLoading = false
            switch result {
            case .success(let catalog):
                self.catalog = catalog
                self.sections = catalog.sections
                self.loadedModification = try? document.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            case .failure(let error):
                self.loadError = error.localizedDescription
            }
        }
    }

    private func reloadIfChanged() {
        let current = try? document.url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        if needsReload || current != loadedModification {
            needsReload = false
            load()
        }
    }

    private func exportAll() {
        guard let catalog else { return }
        isExporting = true
        CatalogService.shared.extractAll(from: catalog) { result in
            isExporting = false
            switch result {
            case .success(let folder):
                SharePresenter.present(folder)
                toast = L("已导出到 App 的导出目录")
            case .failure(let error):
                toast = String(format: L("导出失败：%@"), "\(error.localizedDescription)")
            }
        }
    }

    @ViewBuilder
    private func contextMenu(for rendition: Rendition) -> some View {
        Button {
            UIPasteboard.general.string = rendition.name
            toast = L("已复制名称")
        } label: {
            Label(L("复制名称"), systemImage: "doc.on.doc")
        }

        Button {
            activeSheet = .rendition(RenditionSelection(rendition: rendition))
        } label: {
            Label(L("查看详情"), systemImage: "info.circle")
        }

        if rendition.isEditable {
            Button {
                activeSheet = .rendition(RenditionSelection(rendition: rendition))
            } label: {
                Label(L("替换图片"), systemImage: "photo.badge.arrow.down")
            }
        }

        Button(role: .destructive) {
            delete(rendition)
        } label: {
            Label(L("删除资源"), systemImage: "trash")
        }
    }

    private func delete(_ rendition: Rendition) {
        guard let catalog else { return }
        CatalogService.shared.remove(rendition, from: catalog, fileURL: document.url) { result in
            switch result {
            case .success:
                toast = String(format: L("已删除 %@"), "\(rendition.name)")
                load()
            case .failure(let error):
                toast = String(format: L("删除失败：%@"), "\(error.localizedDescription)")
            }
        }
    }

    // MARK: Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Menu {
                Picker(L("布局"), selection: $layout) {
                    Label(L("网格"), systemImage: "square.grid.2x2").tag(LayoutMode.grid)
                    Label(L("列表"), systemImage: "list.bullet").tag(LayoutMode.list)
                }
                Divider()
                Button {
                    SharePresenter.present(document.url)
                } label: {
                    Label(L("分享 .car"), systemImage: "square.and.arrow.up")
                }
                Button {
                    exportAll()
                } label: {
                    Label(L("导出全部图片"), systemImage: "photo.stack")
                }
                Button {
                    load()
                } label: {
                    Label(L("重新读取"), systemImage: "arrow.clockwise")
                }
                if library.origin(for: document) != nil {
                    Divider()
                    Button {
                        confirmWriteBack = true
                    } label: {
                        Label(L("写回 App 包…"), systemImage: "square.and.arrow.up.on.square")
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
        }
    }
}
