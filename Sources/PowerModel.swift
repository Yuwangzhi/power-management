import AppKit
import Foundation
import IOKit.ps
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct NoticeBanner: Equatable, Identifiable {
    enum Kind: Equatable {
        case success
        case info
        case warning
    }

    let id = UUID()
    let message: String
    let kind: Kind
}

enum BusyAction: Equatable {
    case enabling
    case disabling
    case enablingPasswordless
    case updatingPasswordless
    case removingPasswordless

    var statusText: String {
        switch self {
        case .enabling: return "正在开启防睡眠…"
        case .disabling: return "正在恢复正常睡眠…"
        case .enablingPasswordless: return "等待授权并配置免密切换…"
        case .updatingPasswordless: return "正在更新免密组件…"
        case .removingPasswordless: return "正在停用并移除免密组件…"
        }
    }
}

private final class PowerSourceWatcher {
    private var runLoopSource: CFRunLoopSource?
    private let callback: () -> Void

    init(callback: @escaping () -> Void) {
        self.callback = callback
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx = ctx else { return }
            let watcher = Unmanaged<PowerSourceWatcher>.fromOpaque(ctx).takeUnretainedValue()
            watcher.callback()
        }, context)?.takeRetainedValue() {
            runLoopSource = source
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    deinit {
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }
}

@MainActor
final class PowerModel: ObservableObject {
    private static let autoPasswordlessKey = "com.yuwangzhi.power-management.autoEnablePasswordless"

    @Published var snapshot: PowerSnapshot?
    @Published var isInitialLoading = true
    @Published var isManualRefreshing = false
    @Published var busyAction: BusyAction?
    @Published var notice: NoticeBanner?
    @Published var errorMessage: String?
    @Published var showDiagnostics = false
    @Published var showPasswordlessInfo = false
    @Published var launchAtLogin = false
    @Published var autoEnablePasswordless: Bool {
        didSet {
            UserDefaults.standard.set(autoEnablePasswordless, forKey: Self.autoPasswordlessKey)
        }
    }

    var onUpdate: (() -> Void)?

    private var timer: Timer?
    private var watcher: PowerSourceWatcher?
    private var noticeDismissTask: Task<Void, Never>?
    private var refreshGeneration: UInt64 = 0
    private var isBackgroundPolling = false

    var isBusy: Bool { busyAction != nil }

    init() {
        if UserDefaults.standard.object(forKey: Self.autoPasswordlessKey) == nil {
            self.autoEnablePasswordless = true
        } else {
            self.autoEnablePasswordless = UserDefaults.standard.bool(forKey: Self.autoPasswordlessKey)
        }
        self.launchAtLogin = Self.readLaunchAtLogin()
    }

    func start() {
        timer?.invalidate()
        refresh(manual: false)
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(manual: false) }
        }
        if watcher == nil {
            watcher = PowerSourceWatcher { [weak self] in
                Task { @MainActor in self?.refresh(manual: false) }
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        watcher = nil
        noticeDismissTask?.cancel()
    }

    func refresh(manual: Bool = false) {
        guard busyAction == nil else { return }
        if !manual && isBackgroundPolling { return }
        if manual && isManualRefreshing { return }

        if manual {
            isManualRefreshing = true
        } else {
            isBackgroundPolling = true
        }

        refreshGeneration &+= 1
        let gen = refreshGeneration

        Task {
            let result = await Task.detached(priority: .userInitiated) {
                PowerSnapshot.capture()
            }.value

            if manual {
                isManualRefreshing = false
            } else {
                isBackgroundPolling = false
            }

            guard gen == refreshGeneration, busyAction == nil else { return }
            snapshot = result
            isInitialLoading = false
            launchAtLogin = Self.readLaunchAtLogin()
            onUpdate?()
        }
    }

    func changeMode(enable: Bool) {
        guard busyAction == nil else { return }
        busyAction = enable ? .enabling : .disabling
        dismissNotice()
        refreshGeneration &+= 1

        let wantAutoPasswordless = autoEnablePasswordless

        Task {
            let execution = await Task.detached(priority: .userInitiated) {
                Self.executeSwitch(enable: enable, setupPasswordlessIfNeeded: wantAutoPasswordless)
            }.value

            let freshSnapshot = await Task.detached(priority: .userInitiated) {
                PowerSnapshot.capture()
            }.value

            refreshGeneration &+= 1
            busyAction = nil
            snapshot = freshSnapshot
            isInitialLoading = false
            onUpdate?()

            let outcome = execution.result
            if outcome.status == 0 {
                let succeeded = enable
                    ? freshSnapshot.mode == .keepAwake
                    : (freshSnapshot.mode == .normal && freshSnapshot.screenSaverIdleSeconds == ScreenSaverSettings.defaultSeconds)
                if succeeded {
                    if enable {
                        if execution.installedPasswordlessNow {
                            showNotice("防睡眠已开启，自动屏保设为永不；免密切换已就绪，以后切换不再弹密码。", kind: .success)
                        } else if execution.usedPasswordless {
                            showNotice("已免密开启防睡眠，自动屏保设为永不。", kind: .success)
                        } else {
                            showNotice("防睡眠已开启，自动屏保已设为永不；关闭窗口后仍会持续生效。", kind: .success)
                        }
                    } else {
                        let legacy = outcome.output.contains("Restored legacy normal sleep defaults.")
                        let base = legacy
                            ? "已关闭旧版防睡眠并恢复默认睡眠策略，自动屏保设为 20 分钟。"
                            : "已恢复开启前的电源设置，自动屏保设为 20 分钟。"
                        if execution.installedPasswordlessNow {
                            showNotice("\(base)免密切换已同时就绪。", kind: .success)
                        } else if execution.usedPasswordless {
                            showNotice("已免密关闭防睡眠。\(base)", kind: .success)
                        } else {
                            showNotice(base, kind: .success)
                        }
                    }
                } else {
                    errorMessage = "操作已执行，但系统状态未达到预期。请查看诊断信息。\n\n\(outcome.output.trimmingCharacters(in: .whitespacesAndNewlines))"
                }
            } else if Self.isUserCanceled(outcome.output) {
                showNotice("已取消管理员授权，当前设置未改变。", kind: .info)
            } else {
                errorMessage = "切换未完成。\n\n\(outcome.output.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
        }
    }

    func installOrUpdatePasswordless() {
        guard busyAction == nil else { return }
        let isUpdate = snapshot?.passwordlessStatus.needsUpdate == true
        busyAction = isUpdate ? .updatingPasswordless : .enablingPasswordless
        dismissNotice()
        refreshGeneration &+= 1

        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                Self.runAdminScript("setup-passwordless.sh", arguments: ["install"])
            }.value

            let freshSnapshot = await Task.detached(priority: .userInitiated) {
                PowerSnapshot.capture()
            }.value

            refreshGeneration &+= 1
            busyAction = nil
            snapshot = freshSnapshot
            onUpdate?()

            if outcome.status == 0 && freshSnapshot.passwordlessStatus.isEnabled {
                showNotice(isUpdate ? "免密切换组件已更新至最新版本。" : "免密切换已启用，之后切换防睡眠无需再输入密码。", kind: .success)
            } else if Self.isUserCanceled(outcome.output) {
                showNotice("已取消授权，免密切换状态未改变。", kind: .info)
            } else {
                errorMessage = "配置免密切换失败。\n\n\(outcome.output.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
        }
    }

    func removePasswordless() {
        guard busyAction == nil else { return }
        busyAction = .removingPasswordless
        dismissNotice()
        refreshGeneration &+= 1

        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> CommandResult in
                let status = PasswordlessHelper.inspect()
                if status.isEnabled {
                    let result = PasswordlessHelper.runHelper(action: "uninstall-helper")
                    if result.status == 0 { return result }
                }
                return Self.runAdminScript("setup-passwordless.sh", arguments: ["remove"])
            }.value

            let freshSnapshot = await Task.detached(priority: .userInitiated) {
                PowerSnapshot.capture()
            }.value

            refreshGeneration &+= 1
            busyAction = nil
            snapshot = freshSnapshot
            onUpdate?()

            if outcome.status == 0 && !freshSnapshot.passwordlessStatus.isEnabled {
                showNotice("已停用免密切换，系统助手与 sudoers 规则已清理。", kind: .info)
            } else if Self.isUserCanceled(outcome.output) {
                showNotice("已取消操作。", kind: .info)
            } else {
                errorMessage = "停用免密切换未完成。\n\n\(outcome.output.trimmingCharacters(in: .whitespacesAndNewlines))"
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = Self.readLaunchAtLogin()
            showNotice(launchAtLogin ? "已开启登录时自动启动。" : "已关闭登录时自动启动。", kind: .info)
        } catch {
            launchAtLogin = Self.readLaunchAtLogin()
            errorMessage = "更新登录启动项失败：\(error.localizedDescription)\n\n请确认 Power Management.app 已安装在 /Applications 目录中。"
        }
    }

    func copyDiagnostics() {
        guard let report = formattedDiagnosticsReport() else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        showNotice("诊断信息已复制到剪贴板。", kind: .success)
    }

    func exportDiagnostics() {
        guard let report = formattedDiagnosticsReport() else { return }
        let panel = NSSavePanel()
        panel.title = "导出 Power Management 诊断报告"
        panel.allowedContentTypes = [.plainText]
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        panel.nameFieldStringValue = "PowerManagement-Diagnostics-\(formatter.string(from: Date())).txt"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try report.write(to: url, atomically: true, encoding: .utf8)
                showNotice("诊断报告已保存到 \(url.lastPathComponent)。", kind: .success)
            } catch {
                errorMessage = "保存诊断报告失败：\(error.localizedDescription)"
            }
        }
    }

    func formattedDiagnosticsReport() -> String? {
        guard let snapshot = snapshot else { return nil }
        let version = PasswordlessHelper.appVersion
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        return """
        Power Management v\(version)
        macOS: \(osVersion)
        Captured: \(ISO8601DateFormatter().string(from: snapshot.capturedAt))
        Mode: \(snapshot.mode.rawValue)
        Passwordless: \(snapshot.passwordlessStatus.rawSummary)

        \(snapshot.raw)
        """
    }

    func showNotice(_ message: String, kind: NoticeBanner.Kind, autoDismiss: Bool = true) {
        noticeDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            notice = NoticeBanner(message: message, kind: kind)
        }
        guard autoDismiss else { return }
        let targetId = notice?.id
        noticeDismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                if self?.notice?.id == targetId {
                    withAnimation(.easeOut(duration: 0.25)) {
                        self?.notice = nil
                    }
                }
            }
        }
    }

    func dismissNotice() {
        noticeDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.15)) {
            notice = nil
        }
    }

    private struct SwitchExecution {
        let result: CommandResult
        let usedPasswordless: Bool
        let installedPasswordlessNow: Bool
    }

    nonisolated private static func executeSwitch(enable: Bool, setupPasswordlessIfNeeded: Bool) -> SwitchExecution {
        let status = PasswordlessHelper.inspect()
        if status.isEnabled {
            let direct = PasswordlessHelper.runHelper(action: enable ? "enable" : "disable")
            if direct.status == 0 {
                return SwitchExecution(result: direct, usedPasswordless: true, installedPasswordlessNow: false)
            }
            if !PasswordlessHelper.isAuthFailure(direct) {
                return SwitchExecution(result: direct, usedPasswordless: true, installedPasswordlessNow: false)
            }
            // Fallback to one-time admin prompt if sudoers was removed externally.
            let repaired = runAdminScript("setup-passwordless.sh",
                                          arguments: [enable ? "install-and-enable" : "install-and-disable"])
            return SwitchExecution(result: repaired,
                                   usedPasswordless: false,
                                   installedPasswordlessNow: repaired.status == 0)
        }

        if setupPasswordlessIfNeeded {
            let res = runAdminScript("setup-passwordless.sh",
                                     arguments: [enable ? "install-and-enable" : "install-and-disable"])
            return SwitchExecution(result: res,
                                   usedPasswordless: false,
                                   installedPasswordlessNow: res.status == 0)
        }

        let res = runAdminScript(enable ? "install.sh" : "restore-default-sleep.sh", arguments: [])
        return SwitchExecution(result: res, usedPasswordless: false, installedPasswordlessNow: false)
    }

    nonisolated static func runAdminScript(_ scriptName: String, arguments: [String]) -> CommandResult {
        guard let resources = Bundle.main.resourceURL?.appendingPathComponent("Scripts") else {
            return CommandResult(status: -1, output: "找不到 App 内置的电源管理脚本。")
        }
        let script = resources.appendingPathComponent(scriptName)
        guard FileManager.default.fileExists(atPath: script.path) else {
            return CommandResult(status: -1, output: "找不到内置脚本：\(scriptName)")
        }
        let parts = ["/bin/zsh", Shell.quote(script.path)] + arguments.map { Shell.quote($0) }
        let command = parts.joined(separator: " ")
        let appleScript = "do shell script " + Shell.appleScriptLiteral(command) + " with administrator privileges"
        return Shell.run("/usr/bin/osascript", ["-e", appleScript])
    }

    nonisolated private static func isUserCanceled(_ output: String) -> Bool {
        output.contains("(-128)") || output.contains("User canceled") || output.contains("用户已取消")
    }

    private static func readLaunchAtLogin() -> Bool {
        SMAppService.mainApp.status == .enabled
    }
}
