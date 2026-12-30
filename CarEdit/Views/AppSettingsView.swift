import SwiftUI
import UIKit

/// 设置 tab: AI image API configuration (for dark-icon generation) and
/// the Terminus log tools that used to sit on the home engine card.
@MainActor
struct AppSettingsView: View {
    @ObservedObject private var session = TerminusSession.shared
    @State private var baseURL = AISettings.baseURL
    @State private var apiKey = AISettings.apiKey
    @State private var model = AISettings.model
    @State private var prompt = AISettings.prompt
    @State private var showLog = false
    @State private var toast: String?
    @State private var testing = false

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        aiCard
                        logCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(L("设置"))
            .navigationBarTitleDisplayMode(.large)
            .toast($toast)
            .sheet(isPresented: $showLog) {
                TerminusLogView(session: session)
            }
        }
    }

    // MARK: AI API

    private var aiCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitleRow(title: L("AI 接口（生成深色图标）"), systemImage: "sparkles")

            field(L("接口地址"), text: $baseURL, placeholder: "https://api.openai.com/v1")
            field("API Key", text: $apiKey, placeholder: "sk-…", secure: true)
            field(L("模型名"), text: $model, placeholder: "gpt-image-1")

            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("提示词"))
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Button(L("恢复默认")) {
                        prompt = AISettings.defaultPrompt
                        save()
                    }
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                }
                TextEditor(text: $prompt)
                    .font(.system(size: 13, design: .rounded))
                    .frame(height: 84)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Theme.cardFill.opacity(0.7)))
                    .scrollContentBackground(.hidden)
            }

            HStack(spacing: 10) {
                Button {
                    save()
                    toast = L("已保存")
                } label: {
                    Label(L("保存"), systemImage: "checkmark")
                }
                .buttonStyle(PrimaryActionStyle())

                Button {
                    save()
                    test()
                } label: {
                    if testing {
                        ProgressView().controlSize(.small)
                    } else {
                        Label(L("测试连接"), systemImage: "antenna.radiowaves.left.and.right")
                    }
                }
                .buttonStyle(SecondaryGlassButtonStyle())
                .disabled(testing)
            }

            Text(L("兼容 OpenAI 格式的图像接口（images/edits）。API Key 只存本机钥匙串；生成时图标会发到你填写的接口。"))
                .font(.system(size: 11, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
                .lineSpacing(2)
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private func field(_ title: String, text: Binding<String>,
                       placeholder: String, secure: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textSecondary)
            Group {
                if secure {
                    SecureField(placeholder, text: text)
                } else {
                    TextField(placeholder, text: text)
                }
            }
            .font(.system(size: 13, design: .monospaced))
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Theme.cardFill.opacity(0.7)))
        }
    }

    private func save() {
        AISettings.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        AISettings.apiKey = apiKey.trimmingCharacters(in: .whitespaces)
        AISettings.model = model.trimmingCharacters(in: .whitespaces)
        AISettings.prompt = prompt
    }

    private func test() {
        testing = true
        Task { @MainActor in
            defer { testing = false }
            do {
                toast = try await AISettings.testConnection()
            } catch {
                toast = error.localizedDescription
            }
        }
    }

    // MARK: Log

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionTitleRow(title: L("Terminus 日志"), systemImage: "doc.text.magnifyingglass")
            HStack(spacing: 10) {
                Button {
                    showLog = true
                } label: {
                    Label(L("查看日志"), systemImage: "doc.text.magnifyingglass")
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button {
                    if let url = session.exportReport() {
                        SharePresenter.present(url)
                    } else {
                        toast = L("无法写入日志文件")
                    }
                } label: {
                    Label(L("导出日志"), systemImage: "square.and.arrow.up")
                }
                .buttonStyle(SecondaryGlassButtonStyle())

                Button {
                    UIPasteboard.general.string = session.reportTextForCurrentState()
                    toast = L("日志已复制到剪贴板")
                } label: {
                    Label(L("复制"), systemImage: "doc.on.doc")
                }
                .buttonStyle(SecondaryGlassButtonStyle())
            }
        }
        .padding(16)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }
}
