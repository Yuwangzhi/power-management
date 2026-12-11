import Foundation

@main
struct PowerCoreTests {
    static func main() {
        let custom = """
        Battery Power:
         sleep                1
         displaysleep         5
         disksleep            10
         tcpkeepalive         1
         womp                 0
        AC Power:
         sleep                1
         displaysleep         10
         disksleep            10
         womp                 1
         tcpkeepalive         1
         ttyskeepawake        1
         powernap             1
         lowpowermode         0
        """
        let desktopCustom = """
        AC Power:
         sleep                0
         displaysleep         0
         disksleep            0
         womp                 1
         tcpkeepalive         1
         ttyskeepawake        1
         powernap             1
        """
        let batt = "Now drawing from 'AC Power'\n -InternalBattery-0 (id=123)\t100%; charged; 0:00 remaining present: true"
        func state(_ disabled: Int = 0, _ settings: String = custom,
                   battText: String = batt,
                   systemExtra: String = "",
                   installed: Bool = false, loaded: Bool = false,
                   daemon: String = "", readable: Bool = true,
                   screenSaver: Int? = 0, screenSaverGuard: Bool = true,
                   passwordless: PasswordlessHelperStatus = .notInstalled) -> PowerSnapshot {
            PowerSnapshot.parse(
                system: "System-wide power settings:\n SleepDisabled\t\(disabled)\n\(systemExtra)",
                custom: settings,
                batt: battText, daemon: daemon, installed: installed, loaded: loaded, readable: readable,
                screenSaverIdleSeconds: screenSaver, screenSaverGuardInstalled: screenSaverGuard,
                passwordlessStatus: passwordless
            )
        }

        // Basic modes
        let normal = state()
        assert(normal.mode == .normal)
        assert(normal.hasBattery && normal.isPluggedIn && !normal.isCharging)
        assert(normal.ac["displaysleep"] == 10 && normal.battery["displaysleep"] == 5)
        assert(normal.source == "电源适配器" && normal.batteryPercent == 100 && normal.batteryState == "已充满")
        assert(normal.batteryTimeRemaining == nil)
        assert(normal.issues.isEmpty)

        let awake = custom.replacingOccurrences(of: "sleep                1", with: "sleep                0")
            .replacingOccurrences(of: "displaysleep         5", with: "displaysleep         0")
            .replacingOccurrences(of: "displaysleep         10", with: "displaysleep         0")
            .replacingOccurrences(of: "disksleep            10", with: "disksleep            0")
        let keepAwake = state(1, awake, installed: true, loaded: true, daemon: "last exit code = 0")
        assert(keepAwake.mode == .keepAwake && keepAwake.issues.isEmpty)

        // Partial states & specific issue diagnostics
        let unloaded = state(1, awake, installed: true)
        assert(unloaded.mode == .partial && unloaded.issues.contains(.daemonNotLoaded))

        let failed = state(1, awake, installed: true, loaded: true, daemon: "last exit code = 1")
        assert(failed.mode == .partial && failed.issues.contains(.daemonFailed))

        let policyDrift = state(1, custom, installed: true, loaded: true)
        assert(policyDrift.mode == .partial)
        assert(policyDrift.issues.contains(.acPolicyIncomplete) && policyDrift.issues.contains(.batteryPolicyIncomplete))

        let ssDrift = state(1, awake, installed: true, loaded: true, screenSaver: 1200)
        assert(ssDrift.mode == .partial && ssDrift.issues.contains(.screenSaverNotDisabled))
        assert(state(1, awake, installed: true, loaded: true, screenSaver: nil).mode == .partial)

        let oldGuard = state(1, awake, installed: true, loaded: true, screenSaverGuard: false)
        assert(oldGuard.mode == .partial && oldGuard.issues.contains(.screenSaverGuardMissing))

        assert(state(screenSaver: 1200, screenSaverGuard: false).mode == .normal)
        assert(state(installed: true).mode == .partial)
        assert(state(readable: false).mode == .unavailable)
        assert(state(0, "").mode == .unavailable)

        // Desktop Mac (no Battery Power section)
        let desktop = state(1, desktopCustom, battText: "Now drawing from 'AC Power'\n",
                            installed: true, loaded: true, daemon: "last exit code = 0")
        assert(desktop.mode == .keepAwake)
        assert(!desktop.hasBattery && desktop.isPluggedIn && desktop.batteryPercent == nil)
        assert(desktop.batteryState == "无内置电池")

        // Battery states: discharging, charging, finishing charge, optimized not charging
        let discharging = state(0, custom, battText: "Now drawing from 'Battery Power'\n -InternalBattery-0\t42%; discharging; 1:20 remaining")
        assert(discharging.source == "电池供电" && discharging.batteryPercent == 42)
        assert(discharging.batteryState == "正在使用电池" && !discharging.isCharging && !discharging.isPluggedIn)
        assert(discharging.batteryTimeRemaining == "剩余 1 小时 20 分钟")

        let finishing = state(0, custom, battText: "Now drawing from 'AC Power'\n -InternalBattery-0\t99%; finishing charge; 0:09 remaining present: true")
        assert(finishing.batteryState == "即将充满" && finishing.isCharging)
        assert(finishing.batteryTimeRemaining == "约 9 分钟充满")

        let optimized = state(0, custom, battText: "Now drawing from 'AC Power'\n -InternalBattery-0\t80%; AC attached; not charging present: true")
        assert(optimized.batteryState == "暂未充电（优化电池）" && !optimized.isCharging && optimized.isPluggedIn)
        assert(optimized.batteryTimeRemaining == nil)

        // Sleep preventers extraction
        let withPreventers = state(1, awake,
                                   systemExtra: " sleep 0 (sleep prevented by UURemote, powerd, UURemote)\n displaysleep 0 (display sleep prevented by Antigravity)\n",
                                   installed: true, loaded: true, daemon: "last exit code = 0")
        assert(withPreventers.sleepPreventers == ["UURemote", "powerd"])
        assert(withPreventers.displaySleepPreventers == ["Antigravity"])

        // Formatting helpers
        assert(PowerSnapshot.minutes(nil) == "—" && PowerSnapshot.minutes(0) == "永不" && PowerSnapshot.minutes(15) == "15 分钟")
        assert(ScreenSaverSettings.description(0) == "永不")
        assert(ScreenSaverSettings.description(1200) == "20 分钟后")
        assert(ScreenSaverSettings.description(45) == "45 秒后")
        assert(ScreenSaverSettings.description(nil) == "无法读取")

        // PasswordlessHelper inspection in isolated temp directory
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("pm-helper-test-\(UUID().uuidString)")
        let helperDir = tmpDir.appendingPathComponent("helper")
        let sudoersFile = tmpDir.appendingPathComponent("sudoers-rule")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        try! FileManager.default.createDirectory(at: helperDir, withIntermediateDirectories: true)
        assert(PasswordlessHelper.inspect(currentVersion: "2.0.0", helperDir: helperDir.path, sudoersPath: sudoersFile.path, requireRootOwner: false) == .notInstalled)

        let helperScript = helperDir.appendingPathComponent("power-management-helper.sh")
        let versionFile = helperDir.appendingPathComponent("VERSION")
        try! "#!/bin/zsh\n".write(to: helperScript, atomically: true, encoding: .utf8)
        try! "2.0.0\n".write(to: versionFile, atomically: true, encoding: .utf8)
        try! "rule\n".write(to: sudoersFile, atomically: true, encoding: .utf8)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperDir.path)
        try! FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperScript.path)
        assert(PasswordlessHelper.inspect(currentVersion: "2.0.0", helperDir: helperDir.path, sudoersPath: sudoersFile.path, requireRootOwner: false) == .installed(version: "2.0.0"))
        assert(PasswordlessHelper.inspect(currentVersion: "2.1.0", helperDir: helperDir.path, sudoersPath: sudoersFile.path, requireRootOwner: false) == .outdated(installedVersion: "2.0.0", currentVersion: "2.1.0"))

        // World/group-writable helper must be flagged insecure
        try! FileManager.default.setAttributes([.posixPermissions: 0o777], ofItemAtPath: helperScript.path)
        assert(PasswordlessHelper.inspect(currentVersion: "2.0.0", helperDir: helperDir.path, sudoersPath: sudoersFile.path, requireRootOwner: false) == .insecure)

        // Shell and AppleScript quoting
        let path = "/tmp/Power 中文 'quoted' \"folder\"/$(touch should-not-exist)`whoami`"
        let quoted = Shell.run("/bin/zsh", ["-c", "/usr/bin/printf '%s' " + Shell.quote(path)])
        assert(quoted.status == 0 && quoted.output == path)
        let literal = Shell.run("/usr/bin/osascript", ["-e", "return " + Shell.appleScriptLiteral(path)])
        assert(literal.status == 0 && literal.output.trimmingCharacters(in: .newlines) == path)

        print("PowerCore: modes, desktop Mac, battery states, preventers, issues, passwordless helper checks, and quoting passed.")
    }
}
