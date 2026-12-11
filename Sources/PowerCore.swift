import Foundation
import CoreFoundation

struct CommandResult {
    let status: Int32
    let output: String
}

enum Shell {
    static func run(_ executable: String, _ arguments: [String]) -> CommandResult {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe
        defer { try? pipe.fileHandleForReading.close() }
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return CommandResult(status: process.terminationStatus,
                                 output: String(decoding: data, as: UTF8.self))
        } catch {
            return CommandResult(status: -1, output: error.localizedDescription)
        }
    }

    static func quote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptLiteral(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\n", with: "\\n") + "\""
    }
}

enum PowerMode: String, Codable {
    case normal, keepAwake, partial, unavailable

    var title: String {
        switch self {
        case .normal: return "正常睡眠"
        case .keepAwake: return "防睡眠已开启"
        case .partial: return "防睡眠需要修复"
        case .unavailable: return "暂时无法读取状态"
        }
    }

    var shortTitle: String {
        switch self {
        case .normal: return "正常睡眠"
        case .keepAwake: return "防睡眠"
        case .partial: return "需要修复"
        case .unavailable: return "状态异常"
        }
    }

    var detail: String {
        switch self {
        case .normal:
            return "Mac 按当前电源策略自动睡眠。开启防睡眠会同步关闭自动屏保，适合远程 SSH 与长耗时任务。"
        case .keepAwake:
            return "已禁用自动睡眠与自动屏保，关闭窗口或退出 App 后后台服务仍会持续维持。"
        case .partial:
            return "部分电源策略、自动屏保或后台守护与预期不一致，建议一键修复或恢复正常睡眠。"
        case .unavailable:
            return "无法读取系统电源设置，请刷新状态或展开下方诊断信息排查。"
        }
    }

    var symbol: String {
        switch self {
        case .normal: return "moon.zzz.fill"
        case .keepAwake: return "bolt.shield.fill"
        case .partial: return "exclamationmark.triangle.fill"
        case .unavailable: return "questionmark.circle.fill"
        }
    }

    var menuBarSymbol: String {
        switch self {
        case .normal: return "power"
        case .keepAwake: return "bolt.shield.fill"
        case .partial: return "exclamationmark.triangle.fill"
        case .unavailable: return "questionmark.circle"
        }
    }
}

enum PowerIssue: String, Codable, Equatable, Identifiable {
    case sleepNotDisabled
    case acPolicyIncomplete
    case batteryPolicyIncomplete
    case daemonNotInstalled
    case daemonNotLoaded
    case daemonFailed
    case screenSaverNotDisabled
    case screenSaverGuardMissing

    var id: String { rawValue }

    var title: String {
        switch self {
        case .sleepNotDisabled: return "SleepDisabled 未启用"
        case .acPolicyIncomplete: return "插电策略未完全禁用睡眠"
        case .batteryPolicyIncomplete: return "电池策略未完全禁用睡眠"
        case .daemonNotInstalled: return "后台守护文件未安装"
        case .daemonNotLoaded: return "后台守护服务未运行"
        case .daemonFailed: return "后台守护运行返回错误"
        case .screenSaverNotDisabled: return "自动屏保未设为永不"
        case .screenSaverGuardMissing: return "旧版守护缺少屏保联动"
        }
    }
}

enum PasswordlessHelperStatus: Codable, Equatable {
    case notInstalled
    case installed(version: String)
    case outdated(installedVersion: String, currentVersion: String)
    case insecure

    var isEnabled: Bool {
        switch self {
        case .installed, .outdated: return true
        case .notInstalled, .insecure: return false
        }
    }

    var needsUpdate: Bool {
        if case .outdated = self { return true }
        return false
    }

    var badgeText: String {
        switch self {
        case .installed: return "免密已开启"
        case .outdated: return "免密可更新"
        case .notInstalled: return "未启用免密"
        case .insecure: return "权限异常"
        }
    }

    var detailText: String {
        switch self {
        case .installed(let version):
            return "已安装受控系统助手（v\(version)），切换防睡眠与恢复正常睡眠无需输入密码。"
        case .outdated(let installed, let current):
            return "已安装免密助手（v\(installed)），可一键更新至 v\(current) 以同步最新脚本。"
        case .notInstalled:
            return "授权一次后即可免密切换，仅放行固定开关动作，不保存任何密码。"
        case .insecure:
            return "检测到免密助手权限或属主异常，已停用免密调用；请重新授权修复。"
        }
    }

    var rawSummary: String {
        switch self {
        case .notInstalled: return "not_installed"
        case .installed(let version): return "installed (\(version))"
        case .outdated(let installed, let current): return "outdated (installed=\(installed), current=\(current))"
        case .insecure: return "insecure"
        }
    }
}

enum PasswordlessHelper {
    static let helperDir = "/Library/PrivilegedHelperTools/com.yuwangzhi.power-management"
    static let helperPath = "\(helperDir)/power-management-helper.sh"
    static let versionPath = "\(helperDir)/VERSION"
    static let sudoersPath = "/etc/sudoers.d/com-yuwangzhi-power-management"

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static func inspect(currentVersion: String = appVersion,
                        helperDir: String = helperDir,
                        sudoersPath: String = sudoersPath,
                        requireRootOwner: Bool = true) -> PasswordlessHelperStatus {
        let fm = FileManager.default
        let helperScript = (helperDir as NSString).appendingPathComponent("power-management-helper.sh")
        let versionFile = (helperDir as NSString).appendingPathComponent("VERSION")

        let hasSudoers = fm.fileExists(atPath: sudoersPath)
        let hasHelper = fm.fileExists(atPath: helperScript)
        guard hasSudoers && hasHelper else {
            return .notInstalled
        }

        guard isSecurePath(helperDir, expectExecutable: false, requireRootOwner: requireRootOwner),
              isSecurePath(helperScript, expectExecutable: true, requireRootOwner: requireRootOwner) else {
            return .insecure
        }

        let installedVersion = (try? String(contentsOfFile: versionFile, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        if !currentVersion.isEmpty && installedVersion != currentVersion {
            return .outdated(installedVersion: installedVersion.isEmpty ? "旧版" : installedVersion,
                             currentVersion: currentVersion)
        }
        return .installed(version: installedVersion.isEmpty ? currentVersion : installedVersion)
    }

    static func isSecurePath(_ path: String, expectExecutable: Bool, requireRootOwner: Bool) -> Bool {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: path) else {
            return false
        }
        if let fileType = attrs[.type] as? FileAttributeType, fileType == .typeSymbolicLink {
            return false
        }
        if requireRootOwner {
            guard let owner = attrs[.ownerAccountID] as? NSNumber, owner.intValue == 0 else {
                return false
            }
        }
        guard let perms = attrs[.posixPermissions] as? NSNumber else {
            return false
        }
        let mode = perms.intValue
        // Must not be writable by group or others.
        if (mode & 0o022) != 0 {
            return false
        }
        if expectExecutable && (mode & 0o111) == 0 {
            return false
        }
        return true
    }

    static func runHelper(action: String) -> CommandResult {
        Shell.run("/usr/bin/sudo", ["-n", helperPath, action])
    }

    static func isAuthFailure(_ result: CommandResult) -> Bool {
        guard result.status != 0 else { return false }
        let lower = result.output.lowercased()
        return lower.contains("a password is required")
            || lower.contains("no tty present")
            || lower.contains("not allowed to execute")
            || lower.contains("sudo:")
    }
}

enum ScreenSaverSettings {
    static let defaultSeconds = 20 * 60
    static let guardPath = "/usr/local/sbin/screensaver-settings.sh"
    static let daemonScriptPath = "/usr/local/sbin/codex-power-keepawake.sh"

    static func captureIdleSeconds() -> Int? {
        let domain = "com.apple.screensaver" as CFString
        var anySynced = false
        for host in [kCFPreferencesCurrentHost, kCFPreferencesAnyHost] {
            if CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, host) {
                anySynced = true
            }
            if let value = CFPreferencesCopyValue("idleTime" as CFString, domain, kCFPreferencesCurrentUser, host) {
                if let number = value as? NSNumber, number.intValue >= 0 {
                    return number.intValue
                }
                if let text = value as? String, let parsed = Int(text.trimmingCharacters(in: .whitespaces)), parsed >= 0 {
                    return parsed
                }
                return nil
            }
        }
        return anySynced ? defaultSeconds : nil
    }

    static var guardInstalled: Bool {
        let fm = FileManager.default
        guard fm.isExecutableFile(atPath: guardPath),
              fm.isExecutableFile(atPath: daemonScriptPath),
              let script = try? String(contentsOfFile: daemonScriptPath, encoding: .utf8) else {
            return false
        }
        return script.contains("/screensaver-settings.sh\" 0")
    }

    static func description(_ seconds: Int?) -> String {
        guard let seconds = seconds else { return "无法读取" }
        if seconds == 0 { return "永不" }
        return seconds.isMultiple(of: 60) ? "\(seconds / 60) 分钟后" : "\(seconds) 秒后"
    }
}

struct PowerSnapshot: Codable {
    static let label = "com.yuwangzhi.codex-power-keepawake"
    static let plistPath = "/Library/LaunchDaemons/\(label).plist"

    let capturedAt: Date
    let mode: PowerMode
    let sleepDisabled: Int?
    let daemonInstalled: Bool
    let daemonLoaded: Bool
    let daemonLastExitCode: Int?
    let screenSaverIdleSeconds: Int?
    let screenSaverGuardInstalled: Bool
    let hasBattery: Bool
    let isPluggedIn: Bool
    let isCharging: Bool
    let source: String
    let batteryPercent: Int?
    let batteryState: String
    let batteryTimeRemaining: String?
    let sleepPreventers: [String]
    let displaySleepPreventers: [String]
    let issues: [PowerIssue]
    let passwordlessStatus: PasswordlessHelperStatus
    let ac: [String: Int]
    let battery: [String: Int]
    let raw: String

    static func settings(_ text: String) -> (ac: [String: Int], battery: [String: Int]) {
        var ac: [String: Int] = [:]
        var battery: [String: Int] = [:]
        var section = ""
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed == "AC Power:" { section = "ac"; continue }
            if trimmed == "Battery Power:" { section = "battery"; continue }
            if trimmed.hasSuffix(":") { section = ""; continue }
            let fields = trimmed.split(whereSeparator: { $0.isWhitespace })
            guard fields.count == 2, let value = Int(fields[1]) else { continue }
            if section == "ac" { ac[String(fields[0])] = value }
            if section == "battery" { battery[String(fields[0])] = value }
        }
        return (ac, battery)
    }

    static func extractPreventers(in text: String, marker: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for line in text.components(separatedBy: .newlines) {
            guard let markerRange = line.range(of: marker) else { continue }
            let tail = line[markerRange.upperBound...]
            let listText = tail.prefix(while: { $0 != ")" })
            for rawItem in listText.split(separator: ",") {
                let item = rawItem.trimmingCharacters(in: .whitespaces)
                if !item.isEmpty && seen.insert(item).inserted {
                    result.append(item)
                }
            }
        }
        return result
    }

    static func formatBatteryTime(_ rawBatt: String, isCharging: Bool, isDischarging: Bool) -> String? {
        guard isCharging || isDischarging else { return nil }
        guard let range = rawBatt.range(of: #"\b(\d+):(\d{2})\s+remaining\b"#, options: .regularExpression) else {
            return nil
        }
        let match = String(rawBatt[range])
        let parts = match.split(whereSeparator: { $0 == ":" || $0.isWhitespace })
        guard parts.count >= 2, let hours = Int(parts[0]), let minutes = Int(parts[1]) else {
            return nil
        }
        if hours == 0 && minutes == 0 { return nil }
        let duration: String
        if hours > 0 && minutes > 0 {
            duration = "\(hours) 小时 \(minutes) 分钟"
        } else if hours > 0 {
            duration = "\(hours) 小时"
        } else {
            duration = "\(minutes) 分钟"
        }
        return isCharging ? "约 \(duration)充满" : "剩余 \(duration)"
    }

    static func parse(system: String, custom: String, batt: String,
                      daemon: String, installed: Bool, loaded: Bool,
                      readable: Bool = true, screenSaverIdleSeconds: Int? = nil,
                      screenSaverGuardInstalled: Bool = false,
                      passwordlessStatus: PasswordlessHelperStatus = .notInstalled) -> PowerSnapshot {
        func integer(after key: String, in text: String) -> Int? {
            for line in text.components(separatedBy: .newlines) {
                let fields = line.split(whereSeparator: { $0.isWhitespace })
                if fields.first == Substring(key), fields.count > 1 { return Int(fields[1]) }
            }
            return nil
        }

        let sleepDisabled = integer(after: "SleepDisabled", in: system)
        let values = settings(custom)
        let hasBattery = !values.battery.isEmpty || batt.contains("InternalBattery")

        var daemonExit: Int?
        if let line = daemon.components(separatedBy: .newlines).first(where: { $0.contains("last exit code =") }) {
            daemonExit = Int(line.components(separatedBy: "=").last?.trimmingCharacters(in: .whitespaces) ?? "")
        }

        let acAwake = ["sleep", "displaysleep", "disksleep"].allSatisfy { values.ac[$0] == 0 }
        let batteryAwake = !hasBattery || ["sleep", "displaysleep", "disksleep"].allSatisfy { values.battery[$0] == 0 }
        let allAwake = acAwake && batteryAwake
        let hasSettings = sleepDisabled != nil && values.ac["sleep"] != nil && (!hasBattery || values.battery["sleep"] != nil)

        var issues: [PowerIssue] = []
        let mode: PowerMode
        if !readable || !hasSettings {
            mode = .unavailable
        } else if sleepDisabled == 1 && installed && loaded && allAwake && (daemonExit ?? 0) == 0 &&
                    screenSaverIdleSeconds == 0 && screenSaverGuardInstalled {
            mode = .keepAwake
        } else if sleepDisabled == 1 || installed || loaded {
            mode = .partial
            if sleepDisabled != 1 { issues.append(.sleepNotDisabled) }
            if !acAwake { issues.append(.acPolicyIncomplete) }
            if hasBattery && !batteryAwake { issues.append(.batteryPolicyIncomplete) }
            if !installed { issues.append(.daemonNotInstalled) }
            if !loaded { issues.append(.daemonNotLoaded) }
            if let code = daemonExit, code != 0 { issues.append(.daemonFailed) }
            if screenSaverIdleSeconds != 0 { issues.append(.screenSaverNotDisabled) }
            if !screenSaverGuardInstalled { issues.append(.screenSaverGuardMissing) }
        } else {
            mode = .normal
        }

        let isPluggedIn = batt.contains("'AC Power'")
        let source = isPluggedIn ? "电源适配器" :
            (batt.contains("'Battery Power'") ? "电池供电" : "未知电源")

        let percentage: Int?
        if hasBattery, let range = batt.range(of: #"\d+(?=%)"#, options: .regularExpression) {
            percentage = Int(batt[range])
        } else {
            percentage = nil
        }

        let battLower = batt.lowercased()
        let isDischarging = battLower.contains("discharging")
        let isFinishing = battLower.contains("finishing charge")
        let isNotCharging = battLower.contains("not charging")
        let isCharged = !isDischarging && !isNotCharging && battLower.contains("charged")
        let isCharging = !isDischarging && !isNotCharging && (isFinishing || battLower.contains("charging"))

        let batteryState: String
        if !hasBattery {
            batteryState = "无内置电池"
        } else if isDischarging {
            batteryState = "正在使用电池"
        } else if isNotCharging {
            batteryState = isPluggedIn ? "暂未充电（优化电池）" : "未在充电"
        } else if isFinishing {
            batteryState = "即将充满"
        } else if isCharged {
            batteryState = "已充满"
        } else if isCharging {
            batteryState = "正在充电"
        } else {
            batteryState = "电池状态未知"
        }

        let timeRemaining = hasBattery
            ? formatBatteryTime(batt, isCharging: isCharging, isDischarging: isDischarging)
            : nil

        let sleepPreventers = extractPreventers(in: system, marker: "(sleep prevented by ")
        let displaySleepPreventers = extractPreventers(in: system, marker: "(display sleep prevented by ")

        let rawOutput = """
        pmset -g
        \(system)
        pmset -g custom
        \(custom)
        pmset -g batt
        \(batt)
        launchctl
        \(daemon)
        screen saver
        idleTime = \(screenSaverIdleSeconds.map(String.init) ?? "unavailable")
        background screen saver control installed = \(screenSaverGuardInstalled)
        passwordless helper
        status = \(passwordlessStatus.rawSummary)
        """

        return PowerSnapshot(capturedAt: Date(), mode: mode, sleepDisabled: sleepDisabled,
                             daemonInstalled: installed, daemonLoaded: loaded,
                             daemonLastExitCode: daemonExit,
                             screenSaverIdleSeconds: screenSaverIdleSeconds,
                             screenSaverGuardInstalled: screenSaverGuardInstalled,
                             hasBattery: hasBattery,
                             isPluggedIn: isPluggedIn,
                             isCharging: isCharging,
                             source: source,
                             batteryPercent: percentage,
                             batteryState: batteryState,
                             batteryTimeRemaining: timeRemaining,
                             sleepPreventers: sleepPreventers,
                             displaySleepPreventers: displaySleepPreventers,
                             issues: issues,
                             passwordlessStatus: passwordlessStatus,
                             ac: values.ac, battery: values.battery,
                             raw: rawOutput)
    }

    static func capture() -> PowerSnapshot {
        let system = Shell.run("/usr/bin/pmset", ["-g"])
        let custom = Shell.run("/usr/bin/pmset", ["-g", "custom"])
        let batt = Shell.run("/usr/bin/pmset", ["-g", "batt"])
        let daemon = Shell.run("/bin/launchctl", ["print", "system/\(label)"])
        let passwordless = PasswordlessHelper.inspect()
        return parse(system: system.output, custom: custom.output, batt: batt.output,
                     daemon: daemon.output, installed: FileManager.default.fileExists(atPath: plistPath),
                     loaded: daemon.status == 0,
                     readable: system.status == 0 && custom.status == 0 && batt.status == 0,
                     screenSaverIdleSeconds: ScreenSaverSettings.captureIdleSeconds(),
                     screenSaverGuardInstalled: ScreenSaverSettings.guardInstalled,
                     passwordlessStatus: passwordless)
    }

    static func minutes(_ value: Int?) -> String {
        guard let value = value else { return "—" }
        return value == 0 ? "永不" : "\(value) 分钟"
    }

    var activeProfile: [String: Int] {
        isPluggedIn || !hasBattery ? ac : battery
    }

    var isNormalAndSynced: Bool {
        mode == .normal && screenSaverIdleSeconds == ScreenSaverSettings.defaultSeconds
    }
}
