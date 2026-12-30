import SwiftUI
import UIKit
import Combine

/// Navigation value that pushes the installed-app browser.
struct InstalledAppsRoute: Hashable {}

@MainActor
struct InstalledAppsView: View {
    @Binding var path: NavigationPath
    @ObservedObject private var session = TerminusSession.shared
    /// Scan results are cached for this launch: entering this page again
    /// does not rescan the app directory. Only the first scan after the
    /// engine is ready, 「重新扫描」 and pull-to-refresh scan.
    @ObservedObject private var cache = InstalledAppsCache.shared

    @State private var query = ""
    @State private var showLog = false
    @State private var toast: String?
    @State private var didAppear = false
    @State private var confirmClearCache = false

    private var apps: [InstalledApp] { cache.apps }
    private var scanError: String? { cache.scanError }
    private var isScanning: Bool { cache.isScanning }

    var body: some View {
        ZStack {
            AuroraBackground()
            ScrollView {
                VStack(spacing: 14) {
                    homeHeader
                    engineCard
                    if session.isPrepared {
                        appSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 40)
            }
            .scrollIndicators(.hidden)
            .refreshable {
                // Pull to refresh is an explicit refresh.
                if session.isPrepared { cache.rescan() }
            }
        }
        .navigationTitle("")
        .toolbar(.hidden, for: .navigationBar)
        .confirmationDialog(L("清除全部缓存？"), isPresented: $confirmClearCache,
                            titleVisibility: .visible) {
            Button(L("清除缓存（含原始备份）"), role: .destructive) { clearCache() }
            Button(L("取消"), role: .cancel) {}
        } message: {
            Text(L("将删除图标编辑的工作副本、已安装 App 的原始 car 备份、已安装目录缓存和图标缓存。手动导入的 .car 不受影响。\n\n⚠ 原始备份删掉后，已修改的 App 将无法恢复到真正的原始图标；下次修改时会把当前文件当作原始备份存档。"))
        }
        .navigationDestination(for: InstalledApp.self) { app in
            AppCarsView(app: app, path: $path)
        }
        .sheet(isPresented: $showLog) {
            TerminusLogView(session: session)
        }
        .toast($toast)
        .onAppear {
            guard !didAppear else { return }
            didAppear = true
            session.refreshStatus()
            session.adoptCachedTokensIfPossible()
            if session.isPrepared { cache.scanIfNeeded() }
        }
        .onChange(of: session.state) { newValue in
            if newValue == .ready { cache.scanIfNeeded() }
        }
        .onChange(of: cache.lastScanAt) { newValue in
            guard newValue != nil, cache.scanError == nil else { return }
            toast = String(format: L("扫描完成：%@ 个 App"), "\(cache.apps.count)")
        }
        .onChange(of: cache.scanError) { newValue in
            if let newValue { toast = String(format: L("扫描失败：%@"), "\(newValue)") }
        }
    }

    /// Title + clear-cache live inside the scroll content so they
    /// scroll away instead of pinning to the top.
    private var homeHeader: some View {
        HStack(alignment: .center) {
            Text(L("应用图标"))
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Spacer()
            Button {
                confirmClearCache = true
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .glassControl(cornerRadius: 20)
            }
            .accessibilityLabel(L("清除缓存"))
        }
        .padding(.top, 8)
    }

    private func clearCache() {
        let copies = LibraryStore.shared.clearWorkingCopies()
        let backups = AppBundleWriter.shared.clearAllBackups()
        InstalledAppsCache.shared.clear()
        AppIconImageProvider.clearAll()
        let freed = Format.bytes(copies.bytes + backups.bytes)
        toast = String(format: L("已清除缓存：工作副本 %@ 个、原始备份 %@ 个，释放 %@"), "\(copies.count)", "\(backups.count)", "\(freed)")
    }

    // MARK: Engine card

    private var engineCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            engineHeader
            engineBody
        }
        .padding(16)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
    }

    private var engineHeader: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(engineTint.opacity(0.18))
                    .frame(width: 42, height: 42)
                Image(systemName: "cpu")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(engineTint)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Terminus 访问引擎"))
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(TerminusSession.deviceSummary)
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
            Text(engineBadgeText)
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(engineTint)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Capsule().fill(engineTint.opacity(0.15)))
        }
    }

    private var engineTint: Color {
        switch session.state {
        case .idle: return Theme.accent
        case .preparing: return Theme.amber
        case .ready: return Theme.mint
        case .failed: return Theme.danger
        }
    }

    private var engineBadgeText: String {
        switch session.state {
        case .idle: return L("未开启")
        case .preparing: return L("准备中")
        case .ready: return L("已开启")
        case .failed: return L("失败")
        }
    }

    @ViewBuilder
    private var engineBody: some View {
        if !TerminusSession.osSupported {
            unsupportedBody
        } else {
            switch session.state {
            case .idle:
                idleBody
            case .preparing:
                preparingBody
            case .ready:
                readyBody
            case .failed(let message):
                failedBody(message)
            }
        }
    }

    private var unsupportedBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("当前系统不在引擎支持范围内"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textPrimary)
            Text(L("Terminus 只支持 iOS 27.0–27.2.1（build 24Axxx / 24Bxxx）。其它系统无法越过沙盒读取其它 App 的安装目录，请继续用「导入」打开 .car。"))
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
        }
    }

    private var idleBody: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("开启后可以列出 /var/containers/Bundle/Application 里的已安装 App，并把它们包内的 Assets.car 等资源目录复制进 CarEdit 打开。"))
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            Text(L("首次开启需要联网下载对应系统的 kernelcache（约 1–3 分钟），期间请保持 CarEdit 在前台；同一次开机内再次使用会直接复用令牌。"))
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            Button {
                session.prepare()
            } label: {
                Label(L("开启访问"), systemImage: "lock.open")
            }
            .buttonStyle(PrimaryActionStyle())
            if !session.statusText.isEmpty {
                statusFootnote
            }
        }
    }

    private var preparingBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在准备内核访问，请勿离开此页面…"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            if !session.liveTail.isEmpty {
                liveLogBox
            }
        }
    }

    private var readyBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("本次开机内有效。重新打开 CarEdit 会自动复用令牌，不需要重新运行引擎。"))
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
        }
    }

    private func failedBody(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("开启失败"))
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.danger)
            Text(message)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
                .textSelection(.enabled)
            if !session.statusText.isEmpty {
                statusFootnote
            }
            HStack(spacing: 10) {
                Button {
                    session.prepare()
                } label: {
                    Label(L("重试"), systemImage: "arrow.clockwise")
                }
                .buttonStyle(PrimaryActionStyle())
            }
        }
    }

    private var statusFootnote: some View {
        Text(String(format: L("最近状态：%@"), "\(session.statusText)"))
            .font(.system(size: 10.5, design: .monospaced))
            .foregroundStyle(Theme.textTertiary)
            .textSelection(.enabled)
    }

    private var liveLogBox: some View {
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(session.liveTail.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.controlFill))
    }

    private var logButtons: some View {
        HStack(spacing: 10) {
            Button {
                showLog = true
            } label: {
                Label(L("查看日志"), systemImage: "doc.text.magnifyingglass")
            }
            .buttonStyle(SecondaryGlassButtonStyle())

            Button {
                exportLog()
            } label: {
                Label(L("导出日志"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryGlassButtonStyle())

            Button {
                copyLog()
            } label: {
                Label(L("复制"), systemImage: "doc.on.doc")
            }
            .buttonStyle(SecondaryGlassButtonStyle())
        }
    }

    private var readOnlyNote: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "eye")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
                .padding(.top, 1)
            Text(L("修改图标会直接写回 App 包，写回前自动备份原始 .car，可随时恢复。只显示 .app 根目录的 Assets.car；列表缓存保存，重启也不自动刷新，点「重新扫描」或下拉才更新。"))
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(1.5)
        }
    }

    // MARK: App section

    @ViewBuilder
    private var appSection: some View {
        searchField

        if isScanning && apps.isEmpty {
            HStack(spacing: 10) {
                ProgressView().tint(Theme.textSecondary)
                Text(L("正在扫描已安装的 App…"))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .glassPanel(cornerRadius: 22)
        } else if let scanError {
            VStack(spacing: 10) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 26, weight: .light))
                    .foregroundStyle(Theme.amber)
                Text(scanError)
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                Button(L("重新扫描")) { cache.rescan() }
                    .buttonStyle(SecondaryGlassButtonStyle())
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 24)
            .padding(.horizontal, 16)
            .glassPanel(cornerRadius: 22)
        } else if filteredApps.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(Theme.textTertiary)
                Text(query.isEmpty ? L("没有找到带 .car 的 App") : L("没有匹配的 App"))
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(query.isEmpty ? L("扫描了 /var/containers/Bundle/Application，其中的 App 包里都没有 .car 文件。") : L("换个关键词试试。"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 26)
            .padding(.horizontal, 16)
            .glassPanel(cornerRadius: 22)
        } else {
            HStack {
                Text(String(format: L("%@ 个 App · %@ 个 .car"), "\(filteredApps.count)", "\(totalCars)"))
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                Spacer(minLength: 0)
                Button {
                    session.adoptCachedTokensIfPossible()
                    cache.rescan()
                } label: {
                    if isScanning {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small).tint(Theme.accent)
                            Text(L("扫描中…"))
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                        }
                    } else {
                        Label(L("重新扫描"), systemImage: "arrow.clockwise")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.accent)
            }
            .padding(.horizontal, 4)

            LazyVStack(spacing: 10) {
                ForEach(filteredApps) { app in
                    NavigationLink(value: app) {
                        appRow(app)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Theme.textTertiary)
            TextField(L("搜索 App 名称或 Bundle ID"), text: $query)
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

    private var filteredApps: [InstalledApp] {
        guard !query.isEmpty else { return apps }
        return apps.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.bundleID.localizedCaseInsensitiveContains(query)
        }
    }

    private var totalCars: Int {
        filteredApps.reduce(0) { $0 + $1.cars.count }
    }

    private func appRow(_ app: InstalledApp) -> some View {
        HStack(spacing: 13) {
            AppIconBadge(app: app)
            VStack(alignment: .leading, spacing: 4) {
                Text(app.name)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                    .lineLimit(1)
                Text(app.bundleID)
                    .font(.system(size: 11, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if app.cars.isEmpty {
                        MetaLabel(text: L("无 Assets.car · 图标不可改"))
                    } else {
                        MetaLabel(text: String(format: L("%@ 个 .car"), "\(app.cars.count)"))
                    }
                    Circle().fill(Theme.textTertiary).frame(width: 2.5, height: 2.5)
                    MetaLabel(text: Format.bytes(app.totalCarSize))
                    if !app.version.isEmpty {
                        Circle().fill(Theme.textTertiary).frame(width: 2.5, height: 2.5)
                        MetaLabel(text: "v\(app.version)")
                    }
                }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Theme.textTertiary)
        }
        .padding(.vertical, 11)
        .padding(.horizontal, 13)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
        .contentShape(Rectangle())
    }

    // MARK: Actions

    private func copyLog() {
        UIPasteboard.general.string = session.reportTextForCurrentState()
        toast = L("日志已复制到剪贴板")
    }

    private func exportLog() {
        guard let url = session.exportReport() else {
            toast = L("无法写入日志文件")
            return
        }
        SharePresenter.present(url)
    }
}

/// The app's real icon decoded from its Assets.car (dark variant in dark
/// mode when the app ships one), with a generated letter badge as the
/// placeholder while decoding or when no icon can be read.
struct AppIconBadge: View {
    let app: InstalledApp
    @Environment(\.colorScheme) private var colorScheme
    @State private var icons: AppIconImageProvider.Icons?
    /// Bumped when the icon cache is dropped (list refresh, write-back,
    /// cache clear) so the badge re-reads the icon instead of keeping
    /// the stale image in its @State.
    @State private var iconGeneration = 0

    private var displayImage: UIImage? {
        guard let icons else { return nil }
        if colorScheme == .dark, let dark = icons.dark { return dark }
        return icons.light
    }

    private static let palettes: [[Color]] = [
        [Color(red: 0.38, green: 0.58, blue: 1.00), Color(red: 0.24, green: 0.36, blue: 0.95)],
        [Color(red: 0.38, green: 0.90, blue: 0.82), Color(red: 0.16, green: 0.62, blue: 0.62)],
        [Color(red: 1.00, green: 0.62, blue: 0.40), Color(red: 0.90, green: 0.35, blue: 0.32)],
        [Color(red: 0.76, green: 0.52, blue: 1.00), Color(red: 0.48, green: 0.30, blue: 0.86)],
        [Color(red: 1.00, green: 0.78, blue: 0.38), Color(red: 0.90, green: 0.52, blue: 0.18)],
        [Color(red: 0.42, green: 0.76, blue: 0.98), Color(red: 0.20, green: 0.48, blue: 0.84)]
    ]

    private var palette: [Color] {
        var hash: UInt64 = 1469598103934665603
        for byte in app.bundleID.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return Self.palettes[Int(hash % UInt64(Self.palettes.count))]
    }

    var body: some View {
        Group {
            if let image = displayImage {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 46, height: 46)
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(.white.opacity(0.18), lineWidth: 0.8)
                    )
            } else {
                letterBadge
            }
        }
        .task(id: "\(app.bundleID)|\(iconGeneration)") {
            icons = await AppIconImageProvider.icons(for: app)
        }
        .onReceive(NotificationCenter.default.publisher(for: .appIconCacheDidChange)) { _ in
            iconGeneration += 1
        }
    }

    private var letterBadge: some View {
        RoundedRectangle(cornerRadius: 13, style: .continuous)
            .fill(LinearGradient(colors: palette, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 46, height: 46)
            .overlay(
                Text(String(app.name.prefix(1)))
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(.white.opacity(0.25), lineWidth: 0.8)
            )
    }
}

/// Small capsule button used inside cards.
struct SecondaryGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold, design: .rounded))
            .foregroundStyle(Theme.textPrimary)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(Capsule().fill(Theme.controlFill))
            .overlay(Capsule().strokeBorder(Theme.cardStroke, lineWidth: 0.8))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}
