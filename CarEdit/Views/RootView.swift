import SwiftUI

/// Bottom tab bar: 首页 / 导入 / 关于. On iOS 26+ the system TabView renders
/// the native Liquid Glass tab bar automatically; older systems get
/// the standard tab bar. Both tabs stay alive, so switching back to
/// 首页 keeps its navigation stack, search and scroll position.
struct RootView: View {
    var body: some View {
        TabView {
            LibraryView()
                .tabItem {
                    Label("首页", systemImage: "house.fill")
                }

            ImportView()
                .tabItem {
                    Label("导入", systemImage: "square.and.arrow.down")
                }

            SettingsView()
                .tabItem {
                    Label("关于", systemImage: "info.circle.fill")
                }
        }
    }
}

/// Import tab: the CAR 资源工作台 panel (import button + library
/// stats) moved off the home page, plus how importing works.
struct ImportView: View {
    @EnvironmentObject private var library: LibraryStore
    @State private var showImporter = false
    @State private var isImporting = false
    @State private var toast: String?

    private var visibleDocuments: [CarDocument] {
        library.documents.filter { library.origin(for: $0) == nil }
    }

    private var totalSize: Int64 {
        visibleDocuments.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 16) {
                        workbenchPanel
                        howToCard
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 6)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)

                if isImporting {
                    importingOverlay
                }
            }
            .navigationTitle("导入")
            .navigationBarTitleDisplayMode(.large)
            .sheet(isPresented: $showImporter) {
                DocumentPicker(allowedExtensions: ["car"]) { urls in
                    showImporter = false
                    handlePickedFiles(urls)
                } onCancel: {
                    showImporter = false
                }
                .ignoresSafeArea()
            }
            .toast($toast, symbol: "square.and.arrow.down.fill", tint: Theme.mint)
            .onAppear { library.refresh() }
        }
    }

    private var workbenchPanel: some View {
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
                    showImporter = true
                } label: {
                    Label("导入", systemImage: "plus")
                }
                .buttonStyle(PrimaryActionStyle())
                .fixedSize()
            }

            HStack(spacing: 0) {
                statItem(value: "\(visibleDocuments.count)", title: "个文件")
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

    private var howToCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: "导入方式", systemImage: "square.and.arrow.down")
            Text("点上方「导入」从文件 App 选择 .car 文件；也可以在其他 App 里把 .car 分享到 CarEdit，或把文件放进 CarEdit 的 Documents 文件夹。导入后在「首页」列表里打开浏览和编辑。")
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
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

    private func handlePickedFiles(_ urls: [URL]) {
        guard !urls.isEmpty else {
            toast = "没有选择任何文件"
            return
        }
        isImporting = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            let count = library.importFiles(at: urls)
            isImporting = false
            if count > 0 {
                toast = "已导入 \(count) 个文件，回首页查看"
            } else if let error = library.lastError {
                toast = error
            } else {
                toast = "只能导入 .car 资源目录文件"
            }
        }
    }
}
