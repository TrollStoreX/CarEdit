import SwiftUI
import AssetCatalogKit

struct SettingsView: View {
    @Environment(\.openURL) private var openURL
    @State private var toast: String?
    @State private var licenseSheet: LicenseSheet?

    enum LicenseSheet: Identifiable {
        case terminus
        case caredit
        var id: String { self == .terminus ? "terminus" : "caredit" }
        var title: String { self == .terminus ? L("Terminus 开源协议") : L("CarEdit 开源协议") }
        var resource: (name: String, ext: String?) {
            self == .terminus ? ("LICENSE", "txt") : ("LICENSE", nil)
        }
    }

    /// Creator / distribution channel.
    private let creatorURL = URL(string: "https://t.me/iOS_TrollStore")!

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    private var sdk: String {
        Bundle.main.infoDictionary?["DTSDKName"] as? String ?? "—"
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        telegramCard
                        aboutCard
                        licenseCard
                        Text(L("Made for sideloading · 不收集任何数据"))
                            .font(.system(size: 11, design: .rounded))
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.top, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(L("关于"))
            .navigationBarTitleDisplayMode(.large)
            .toast($toast)
        }
    }

    /// Telegram channel — first row of the 关于 tab.
    private var telegramCard: some View {
        Link(destination: creatorURL) {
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
            .cardStroke(20)
        }
        .buttonStyle(.plain)
    }

    private var aboutCard: some View {
        VStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.accentGradient)
                    .frame(width: 76, height: 76)
                    .shadow(color: Theme.accentDeep.opacity(0.5), radius: 18, y: 8)
                Image(systemName: "square.stack.3d.up.fill")
                    .font(.system(size: 32, weight: .regular))
                    .foregroundStyle(.white)
            }
            VStack(spacing: 3) {
                Text("CarEdit")
                    .font(.system(size: 21, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Text(String(format: L("版本 %@ · %@"), "\(version)", "\(sdk)"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
            Text(L("iOS 上的 .car 资源目录编辑器：查看、预览、替换图标并直接保存。"))
                .font(.system(size: 12, weight: .regular, design: .rounded))
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.textSecondary)
                .padding(.horizontal, 12)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 20)
        .glassPanel(cornerRadius: 24)
        .cardStroke(24)
    }

    private var diagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionTitleRow(title: L("CoreUI 接口诊断"), systemImage: "stethoscope")
                Spacer()
                Text(CoreUIKit.isAvailable ? L("可用") : L("不可用"))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundStyle(CoreUIKit.isAvailable ? Theme.mint : Color.red.opacity(0.9))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.controlFill))
            }

            VStack(spacing: 0) {
                ForEach(CoreUIKit.diagnostics.indices, id: \.self) { index in
                    let item = CoreUIKit.diagnostics[index]
                    HStack(spacing: 8) {
                        Image(systemName: item.1 ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(item.1 ? Theme.mint : Color.red.opacity(0.85))
                        Text(item.0)
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                    if index != CoreUIKit.diagnostics.count - 1 {
                        Divider().overlay(Theme.hairline)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.cardFill.opacity(0.7))
            )

            Text(L("这些是 iOS 自带的 CoreUI 私有接口。替换「图标 / 图片」类资源需要 CSIGenerator 与 CUIMutableCommonAssetStorage。"))
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private var receiverCard: some View {
        let counts = LibraryStore.shared.pendingFileCounts()
        let fileSharing = Bundle.main.object(forInfoDictionaryKey: "UIFileSharingEnabled") as? Bool ?? false
        let inPlace = Bundle.main.object(forInfoDictionaryKey: "LSSupportsOpeningDocumentsInPlace") as? Bool ?? false
        return VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("接收诊断"), systemImage: "tray.and.arrow.down")

            VStack(spacing: 0) {
                infoRow(L("文件共享（UIFileSharingEnabled）"), fileSharing ? L("开") : L("关"))
                Divider().overlay(Theme.hairline)
                infoRow(L("就地打开（OpeningDocumentsInPlace）"), inPlace ? L("开") : L("关"))
                Divider().overlay(Theme.hairline)
                infoRow(L("最近 openURL"), LibraryStore.shared.lastOpenURLDescription)
                Divider().overlay(Theme.hairline)
                infoRow("Documents/Inbox", String(format: L("%@ 个 .car"), "\(counts.inbox)"))
                Divider().overlay(Theme.hairline)
                infoRow(L("Documents 根目录"), String(format: L("%@ 个 .car"), "\(counts.documents)"))
                Divider().overlay(Theme.hairline)
                infoRow(L("资料库"), String(format: L("%@ 个 .car"), "\(counts.library)"))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.cardFill.opacity(0.7))
            )

            Text(L("文件共享与就地打开都显示「开」时，文件 App → 浏览 → 我的 iPhone 里才会出现 CarEdit。若分享后「最近 openURL」一直是「尚未收到」，说明 iOS 没把文件交给 CarEdit；可把 .car 拖进 文件 App → 我的 iPhone → CarEdit，回到 App 会自动导入。"))
                .font(.system(size: 10.5, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(title)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
            Spacer(minLength: 8)
            Text(value)
                .font(.system(size: 11, weight: .medium, design: .monospaced))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.trailing)
                .lineLimit(2)
                .truncationMode(.middle)
        }
        .padding(.vertical, 8)
    }

    private var usageCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("怎么用"), systemImage: "sparkles")
            tip("1", L("从文件 App 导入 .car；也可以把 .car 拖进 文件 App → 我的 iPhone → CarEdit。"))
            tip("2", L("点开文件浏览全部资源，支持搜索与按类型筛选。"))
            tip("3", L("点开任一图标 / 图片，用相册里的新图替换，自动写回 .car。"))
            tip("4", L("右上角「分享」把改好的 .car 导出，交给签名工具重签或交给其他 App。"))
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private func tip(_ index: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Text(index)
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Theme.accent)
                .frame(width: 17, height: 17)
                .background(Circle().fill(Theme.accent.opacity(0.16)))
            Text(text)
                .font(.system(size: 12, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(2)
            Spacer(minLength: 0)
        }
    }

    private var licenseCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitleRow(title: L("开源许可"), systemImage: "doc.text")
            Text(L("CarEdit 以 GNU GPL-3.0 授权。\n\n资源目录的解析与写入逻辑基于 Santander 与 SantanderWrappers（MIT License，© Serena）；CoreUI 私有接口声明来自同一 MIT 授权项目。\n\n「已安装 App」的沙盒访问引擎移植自 FilzaJailed27（GPL-3.0）及其内置的 Terminus（GPL-3.0，© The Terminus Team）、libgrabkernel2 与 partial（MIT）。完整许可见 App 内 LICENSE 与 Terminus LICENSE.txt。\n\n图标替换与注销桌面借鉴 huami1314/Facet（GPL-3.0）：分层图标拍平、全图标条目替换、IconServices 缓存失效、深色外观编号约定与 NeoSpring 注销兜底（经 Facet 转引 Nouvborne/Ketamine、rooootdev/neospring 等 GPL-3.0 实现）。"))
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
                .lineSpacing(3)

            VStack(spacing: 0) {
                licenseLink("Santander / SantanderWrappers", "github.com/SerenaKit/SantanderWrappers",
                            "https://github.com/SerenaKit/SantanderWrappers")
                Divider().overlay(Theme.hairline)
                licenseLink("FilzaJailed27 / Terminus", "github.com/34306/FilzaJailed27",
                            "https://github.com/34306/FilzaJailed27")
                Divider().overlay(Theme.hairline)
                licenseLink("Facet", "github.com/huami1314/Facet",
                            "https://github.com/huami1314/Facet")
                Divider().overlay(Theme.hairline)
                licenseLink("Ketamine", "github.com/Nouvborne/Ketamine",
                            "https://github.com/Nouvborne/Ketamine")
                Divider().overlay(Theme.hairline)
                licenseLink("NeoSpring", "github.com/rooootdev/neospring",
                            "https://github.com/rooootdev/neospring")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Theme.cardFill.opacity(0.7))
            )

            HStack(spacing: 10) {
                Button(L("Terminus 协议全文")) { licenseSheet = .terminus }
                    .buttonStyle(SecondaryGlassButtonStyle())
                Button(L("CarEdit 协议全文")) { licenseSheet = .caredit }
                    .buttonStyle(SecondaryGlassButtonStyle())
            }
            .padding(.top, 4)
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
        .sheet(item: $licenseSheet) { sheet in
            LicenseTextView(title: sheet.title, resource: sheet.resource)
        }
    }

    private func licenseLink(_ title: String, _ subtitle: String, _ url: String) -> some View {
        Link(destination: URL(string: url)!) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textPrimary)
                    Text(subtitle)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Theme.textTertiary)
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.up.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: Creator

    private var creatorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitleRow(title: L("创作者链接"), systemImage: "paperplane")

            Button {
                openURL(creatorURL)
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(
                                LinearGradient(
                                    colors: [Color(red: 0.26, green: 0.72, blue: 0.98),
                                             Color(red: 0.13, green: 0.52, blue: 0.86)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .frame(width: 42, height: 42)
                        Image(systemName: "paperplane.fill")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Telegram 巨魔商店"))
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundStyle(Theme.textPrimary)
                        Text("t.me/iOS_TrollStore")
                            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                            .foregroundStyle(Theme.textTertiary)
                    }

                    Spacer(minLength: 6)

                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(Theme.textTertiary)
                }
                .padding(12)
                .background(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .fill(Theme.cardFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(Theme.cardStroke, lineWidth: 0.8)
                )
                .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }
}

/// Full bundled license text (Terminus LICENSE.txt / CarEdit LICENSE),
/// both shipped as bundle resources.
struct LicenseTextView: View {
    let title: String
    let resource: (name: String, ext: String?)
    @Environment(\.dismiss) private var dismiss

    private var text: String {
        guard let url = Bundle.main.url(forResource: resource.name, withExtension: resource.ext),
              let content = try? String(contentsOf: url, encoding: .utf8) else {
            return L("未能读取协议文件。")
        }
        return content
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(text)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .textSelection(.enabled)
            }
            .background(AuroraBackground())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L("完成")) { dismiss() }
                }
            }
        }
    }
}
