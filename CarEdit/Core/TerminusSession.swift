import Foundation
import UIKit
import Combine

/// State of the Terminus sandbox access for this launch, plus the log it produces.
///
/// Only one kernel session can run at a time, so every view talks to the same
/// shared object and every heavy call goes through `TerminusController`.
@MainActor
final class TerminusSession: ObservableObject {
    static let shared = TerminusSession()

    enum State: Equatable {
        case idle
        case preparing
        case ready
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var statusText: String = ""
    @Published private(set) var liveTail: [String] = []
    @Published private(set) var failureMessage: String = ""
    @Published private(set) var logFileURL: URL?

    static var osSupported: Bool { TerminusController.osSupported }
    static var deviceSummary: String { TerminusController.deviceSummary }
    static var appVersion: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private var timer: Timer?
    private var ticks = 0
    private var runStartedAt: Date?

    private init() {
        statusText = TerminusController.recordedStatus
    }

    var isPrepared: Bool {
        TerminusController.shared.isPrepared || state == .ready
    }

    /// Cheap attempt to reuse the tokens issued earlier in this boot.
    func adoptCachedTokensIfPossible() {
        guard state == .idle, !TerminusController.shared.isPrepared else { return }
        TerminusController.shared.adoptCachedTokens { [weak self] adopted in
            Task { @MainActor in
                guard adopted, let self else { return }
                self.statusText = TerminusController.recordedStatus
                self.state = .ready
                self.repairLeftoverWindowIfNeeded()
            }
        }
    }

    /// A write-back killed in the middle can leave the Terminus bundle window
    /// open (no app can launch until it is closed). Repair it as soon as the
    /// tokens are usable again.
    private func repairLeftoverWindowIfNeeded() {
        guard TerminusController.hasLeftoverBundleWindow else { return }
        TerminusController.shared.closeBundleWindow { [weak self] ok in
            Task { @MainActor in
                if ok { self?.statusText = TerminusController.recordedStatus }
            }
        }
    }

    /// Runs the full Terminus session (or reuses cached tokens).
    func prepare() {
        guard state != .preparing else { return }
        AppPaths.createDirectoriesIfNeeded()
        state = .preparing
        failureMessage = ""
        liveTail = []
        ticks = 0
        runStartedAt = Date()

        let url = AppPaths.logs.appendingPathComponent("run-\(Self.fileStamp()).log")
        logFileURL = url
        writeReport(to: url, outcome: L("进行中"), message: "")
        startPolling()

        TerminusController.shared.prepare { [weak self] ok, message in
            Task { @MainActor in
                guard let self else { return }
                self.stopPolling()
                self.statusText = TerminusController.recordedStatus
                if ok {
                    self.state = .ready
                    self.repairLeftoverWindowIfNeeded()
                    self.writeReport(to: url, outcome: L("成功"), message: message)
                } else {
                    self.failureMessage = message
                    self.state = .failed(message)
                    self.writeReport(to: url, outcome: L("失败"), message: message)
                }
            }
        }
    }

    // MARK: Live log

    private func startPolling() {
        stopPolling()
        let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollOnce() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    private func pollOnce() {
        ticks += 1
        let lines = TerminusController.engineLog
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map(String.init)
        if !lines.isEmpty {
            liveTail = Array(lines.suffix(7))
        }
        // Persist while running: if the exploit takes the device down, the
        // log up to that point is already on disk.
        if ticks % 5 == 0, let url = logFileURL {
            writeReport(to: url, outcome: L("进行中"), message: "")
        }
    }

    // MARK: Reports

    static func fileStamp(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: date)
    }

    static func displayStamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: date)
    }

    /// Full diagnostic text: app/device info, engine status and the head+tail log.
    func reportText(outcome: String, message: String) -> String {
        var lines: [String] = []
        lines.append("CarEdit \(Self.appVersion)")
        lines.append(String(format: L("设备: %@"), "\(Self.deviceSummary)"))
        lines.append(String(format: L("时间: %@"), "\(Self.displayStamp(Date()))"))
        lines.append(String(format: L("系统支持: %@"), "\(Self.osSupported ? L("是（iOS 27.0–27.2.1）") : L("否（仅支持 iOS 27.0–27.2.1）"))"))
        lines.append(String(format: L("结果: %@%@"), "\(outcome)", "\(message.isEmpty ? "" : " — \(message)")"))
        lines.append(String(format: L("引擎状态: %@"), "\(TerminusController.recordedStatus)"))
        if let started = runStartedAt, state == .preparing || outcome == L("进行中") {
            lines.append(String(format: L("已运行: %@ 秒"), "\(Int(Date().timeIntervalSince(started)))"))
        }
        lines.append("")
        lines.append(L("--- 引擎日志（本次进程）---"))
        let log = TerminusController.engineLog
        lines.append(log.isEmpty ? L("(暂无日志)") : log)
        return lines.joined(separator: "\n") + "\n"
    }

    func writeReport(to url: URL, outcome: String, message: String) {
        let text = reportText(outcome: outcome, message: message)
        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Latest one-line status without running anything.
    func refreshStatus() {
        statusText = TerminusController.recordedStatus
    }

    /// Writes a fresh report reflecting the current state and returns its URL
    /// (used by the Share button).
    func exportReport() -> URL? {
        AppPaths.createDirectoriesIfNeeded()
        let url = AppPaths.logs.appendingPathComponent("CarEdit-Terminus-\(Self.fileStamp()).log")
        let outcome: String
        var message = ""
        switch state {
        case .idle: outcome = L("未运行")
        case .preparing: outcome = L("进行中")
        case .ready: outcome = L("成功")
        case .failed(let reason):
            outcome = L("失败")
            message = reason
        }
        writeReport(to: url, outcome: outcome, message: message)
        return url
    }

    func reportTextForCurrentState() -> String {
        let outcome: String
        var message = ""
        switch state {
        case .idle: outcome = L("未运行")
        case .preparing: outcome = L("进行中")
        case .ready: outcome = L("成功")
        case .failed(let reason):
            outcome = L("失败")
            message = reason
        }
        return reportText(outcome: outcome, message: message)
    }

    /// Saved reports, newest first.
    static func savedReports() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: AppPaths.logs,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls
            .filter { $0.pathExtension.lowercased() == "log" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
