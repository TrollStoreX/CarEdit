import SwiftUI
import UIKit

/// Full diagnostic log for the Terminus sandbox session: what ran, what the
/// engine logged, and saved reports from earlier runs. Copy / export are the
/// main actions, so a failed exploit is never a mystery.
@MainActor
struct TerminusLogView: View {
    @ObservedObject var session: TerminusSession
    @Environment(\.dismiss) private var dismiss

    @State private var toast: String?
    @State private var reports: [URL] = []

    private var reportText: String {
        session.reportTextForCurrentState()
    }

    var body: some View {
        NavigationStack {
            ZStack {
                AuroraBackground()
                ScrollView {
                    VStack(spacing: 14) {
                        summaryCard
                        actionRow
                        logCard
                        savedReportsCard
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .padding(.bottom, 40)
                }
                .scrollIndicators(.hidden)
            }
            .navigationTitle(L("引擎日志"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(L("完成")) { dismiss() }
                }
            }
            .toast($toast)
            .onAppear { reports = TerminusSession.savedReports() }
        }
    }

    // MARK: Summary

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                stateDot
                Text(stateTitle)
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                if case .preparing = session.state {
                    ProgressView().controlSize(.small).tint(Theme.textSecondary)
                }
            }
            infoRow(L("设备"), TerminusSession.deviceSummary)
            infoRow("App", "CarEdit \(TerminusSession.appVersion)")
            infoRow(L("系统支持"), TerminusSession.osSupported ? L("是（iOS 27.0–27.2.1）") : L("否（仅 iOS 27.0–27.2.1）"))
            let status = session.statusText.isEmpty ? TerminusController.recordedStatus : session.statusText
            if !status.isEmpty {
                infoRow(L("最近状态"), status)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 22)
        .cardStroke(22)
    }

    private var stateDot: some View {
        Circle()
            .fill(stateColor)
            .frame(width: 9, height: 9)
            .shadow(color: stateColor.opacity(0.6), radius: 5)
    }

    private var stateColor: Color {
        switch session.state {
        case .idle: return Theme.textTertiary
        case .preparing: return Theme.amber
        case .ready: return Theme.mint
        case .failed: return Theme.danger
        }
    }

    private var stateTitle: String {
        switch session.state {
        case .idle: return L("未运行")
        case .preparing: return L("正在运行…")
        case .ready: return L("访问已开启")
        case .failed: return L("开启失败")
        }
    }

    private func infoRow(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundStyle(Theme.textTertiary)
            Text(value)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .textSelection(.enabled)
        }
    }

    // MARK: Actions

    private var actionRow: some View {
        HStack(spacing: 10) {
            Button {
                UIPasteboard.general.string = reportText
                toast = L("已复制全部日志")
            } label: {
                Label(L("复制全文"), systemImage: "doc.on.doc")
            }
            .buttonStyle(SecondaryGlassButtonStyle())

            Button {
                exportReport()
            } label: {
                Label(L("导出文件"), systemImage: "square.and.arrow.up")
            }
            .buttonStyle(SecondaryGlassButtonStyle())

            Button {
                reports = TerminusSession.savedReports()
                toast = L("已刷新")
            } label: {
                Label(L("刷新"), systemImage: "arrow.clockwise")
            }
            .buttonStyle(SecondaryGlassButtonStyle())
        }
    }

    // MARK: Log text

    private var logCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("本次日志"))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 0)
                Text(String(format: L("%@ 字"), "\(reportText.count)"))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Theme.textTertiary)
            }
            Text(reportText)
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(Theme.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.controlFill))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.cardStroke, lineWidth: 0.8))
    }

    // MARK: Saved reports

    @ViewBuilder
    private var savedReportsCard: some View {
        if !reports.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(String(format: L("已保存的报告（%@）"), "\(reports.count)"))
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(Theme.textPrimary)

                ForEach(reports, id: \.self) { url in
                    HStack(spacing: 10) {
                        Image(systemName: "doc.text")
                            .font(.system(size: 13))
                            .foregroundStyle(Theme.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(url.lastPathComponent)
                                .font(.system(size: 12, weight: .medium, design: .monospaced))
                                .foregroundStyle(Theme.textPrimary)
                                .lineLimit(1)
                            if let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]) {
                                MetaLabel(text: "\(Format.bytes(values.fileSize ?? 0)) · \(Self.stamp(values.contentModificationDate))")
                            }
                        }
                        Spacer(minLength: 0)
                        Button {
                            SharePresenter.present(url)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(Theme.controlFill))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 2)
                }

                Text(L("报告同时保存在 Documents/CarEdit Logs，可通过「文件」App 取走。"))
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundStyle(Theme.textTertiary)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel(cornerRadius: 20)
            .cardStroke(20)
        }
    }

    static func stamp(_ date: Date?) -> String {
        guard let date else { return "—" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    private func exportReport() {
        guard let url = session.exportReport() else {
            toast = L("无法写入日志文件")
            return
        }
        reports = TerminusSession.savedReports()
        SharePresenter.present(url)
    }
}
