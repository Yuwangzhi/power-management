import AppKit
import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: PowerModel
    @Environment(\.colorScheme) private var scheme

    private var snapshot: PowerSnapshot? { model.snapshot }
    private var mode: PowerMode { snapshot?.mode ?? .unavailable }
    private var accent: Color { AppTheme.accent(for: scheme) }
    private var modeColor: Color {
        snapshot == nil ? accent : AppTheme.color(for: mode, scheme: scheme)
    }

    private var canEnableKeepAwake: Bool {
        guard let snap = snapshot, !model.isBusy else { return false }
        return snap.mode != .keepAwake && snap.mode != .unavailable
    }

    private var canRestoreNormal: Bool {
        guard let snap = snapshot, !model.isBusy else { return false }
        return snap.mode != .unavailable && !snap.isNormalAndSynced
    }

    private var restoreButtonTitle: String {
        if let snap = snapshot, snap.mode == .normal,
           snap.screenSaverIdleSeconds != ScreenSaverSettings.defaultSeconds {
            return "重置屏保为 20 分钟"
        }
        return "恢复正常睡眠"
    }

    var body: some View {
        VStack(spacing: 0) {
            titleBarHeader
            Divider().opacity(scheme == .dark ? 0.35 : 0.6)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    heroModeCard
                    if let notice = model.notice {
                        noticeView(notice)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                    telemetryGrid
                    policyCard
                    preferencesCard
                    diagnosticsCard
                    footer
                }
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 18)
            }
        }
        .ignoresSafeArea(.container, edges: .top)
        .background(AppTheme.windowBackground(for: scheme))
        .frame(minWidth: 680, minHeight: 620)
        .tint(accent)
        .alert("操作未完成", isPresented: Binding(
            get: { model.errorMessage != nil },
            set: { if !$0 { model.errorMessage = nil } }
        )) {
            Button("知道了", role: .cancel) { model.errorMessage = nil }
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    // MARK: - Integrated Title Bar Header

    private var titleBarHeader: some View {
        HStack(spacing: 12) {
            // Reserve breathing room for macOS window traffic lights.
            Spacer().frame(width: 72)
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)
                .shadow(color: accent.opacity(0.25), radius: 4, x: 0, y: 1)

            VStack(alignment: .leading, spacing: 1) {
                Text("Power Management")
                    .font(.system(size: 14, weight: .semibold))
                Text("系统级防睡眠与电源策略管理")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if let snap = snapshot {
                if snap.passwordlessStatus.isEnabled {
                    StatusPill(snap.passwordlessStatus.needsUpdate ? "免密可更新" : "免密就绪",
                               icon: "bolt.horizontal.circle.fill",
                               color: snap.passwordlessStatus.needsUpdate ? AppTheme.warning(for: scheme) : AppTheme.healthy(for: scheme))
                }
                StatusPill(snap.mode.shortTitle, icon: snap.mode.symbol, color: modeColor)
            }

            Button {
                model.refresh(manual: true)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11.5, weight: .medium))
                        .rotationEffect(.degrees(model.isManualRefreshing ? 360 : 0))
                        .animation(model.isManualRefreshing ? .linear(duration: 0.7).repeatForever(autoreverses: false) : .default,
                                   value: model.isManualRefreshing)
                    Text("刷新")
                        .font(.system(size: 12, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .keyboardShortcut("r", modifiers: .command)
            .disabled(model.isBusy || model.isManualRefreshing)
            .accessibilityIdentifier("refreshStatus")
        }
        .padding(.trailing, 18)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(AppTheme.cardSurface(for: scheme).opacity(scheme == .dark ? 0.72 : 0.90))
    }

    // MARK: - Hero Mode Control Card

    private var heroModeCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [modeColor.opacity(0.24), modeColor.opacity(0.10)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 48, height: 48)
                        .overlay(
                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                .strokeBorder(modeColor.opacity(0.32), lineWidth: 1)
                        )
                    Image(systemName: snapshot == nil ? "ellipsis.circle" : mode.symbol)
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundStyle(modeColor)
                }

                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(snapshot == nil ? "正在读取系统电源状态…" : mode.title)
                            .font(.system(size: 20, weight: .bold))
                            .accessibilityIdentifier("currentPowerMode")

                        if let snap = snapshot, snap.mode == .keepAwake {
                            HStack(spacing: 4) {
                                Circle()
                                    .fill(modeColor)
                                    .frame(width: 7, height: 7)
                                Text("后台持续守护中")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(modeColor)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(modeColor.opacity(0.12), in: Capsule())
                        }
                    }

                    Text(snapshot == nil ? "正在采集 pmset、后台服务与自动屏保状态。" : mode.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }

            // Show specific mismatch reasons when partial
            if let snap = snapshot, snap.mode == .partial, !snap.issues.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("检测到以下不一致项：")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(AppTheme.warning(for: scheme))
                    FlowChipRow(items: snap.issues.map(\.title),
                                color: AppTheme.warning(for: scheme),
                                icon: "exclamationmark.circle.fill")
                }
                .padding(11)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(AppTheme.warning(for: scheme).opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            // Action Controls Row
            HStack(spacing: 10) {
                Button {
                    model.changeMode(enable: true)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: mode == .partial ? "wrench.and.screwdriver.fill" : "bolt.fill")
                        Text(mode == .partial ? "修复并开启防睡眠" : "开启防睡眠")
                    }
                    .frame(minWidth: 136)
                }
                .buttonStyle(PrimaryActionButtonStyle(tintColor: mode == .partial ? AppTheme.warning(for: scheme) : accent))
                .disabled(!canEnableKeepAwake)
                .accessibilityIdentifier("enableKeepAwake")

                Button {
                    model.changeMode(enable: false)
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "moon.fill")
                        Text(restoreButtonTitle)
                    }
                    .frame(minWidth: 132)
                }
                .buttonStyle(SecondaryActionButtonStyle())
                .disabled(!canRestoreNormal)
                .accessibilityIdentifier("restoreSleep")

                Spacer(minLength: 8)

                if let busy = model.busyAction {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(busy.statusText)
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                } else if let snap = snapshot, snap.passwordlessStatus.isEnabled {
                    HStack(spacing: 5) {
                        Image(systemName: "checkmark.seal.fill")
                            .foregroundStyle(AppTheme.healthy(for: scheme))
                        Text("切换免输密码")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Inline one-time passwordless opt-in when not yet configured
            if let snap = snapshot, !snap.passwordlessStatus.isEnabled {
                HStack(spacing: 10) {
                    Toggle(isOn: $model.autoEnablePasswordless) {
                        Text("下次授权切换时同时启用免密切换（之后切换不再弹密码）")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    .toggleStyle(.checkbox)
                    .disabled(model.isBusy)

                    Spacer()

                    Button("立即配置免密") {
                        model.installOrUpdatePasswordless()
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 12, weight: .medium))
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("setupPasswordlessInline")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(AppTheme.cardSurface(for: scheme))
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [modeColor.opacity(scheme == .dark ? 0.16 : 0.085), Color.clear],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            }
            .shadow(color: Color.black.opacity(scheme == .dark ? 0.28 : 0.055),
                    radius: 12, x: 0, y: 3)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(modeColor.opacity(scheme == .dark ? 0.30 : 0.22), lineWidth: 1)
        )
    }

    // MARK: - Inline Feedback Banner

    private func noticeView(_ banner: NoticeBanner) -> some View {
        let color: Color = {
            switch banner.kind {
            case .success: return AppTheme.healthy(for: scheme)
            case .info: return accent
            case .warning: return AppTheme.warning(for: scheme)
            }
        }()
        let icon: String = {
            switch banner.kind {
            case .success: return "checkmark.circle.fill"
            case .info: return "info.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            }
        }()
        return HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(color)
            Text(banner.message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("operationNotice")
            Spacer()
            Button {
                model.dismissNotice()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(color.opacity(scheme == .dark ? 0.16 : 0.10),
                    in: RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(color.opacity(0.26), lineWidth: 1)
        )
    }

    // MARK: - 4-Card Live Telemetry Grid

    private var telemetryGrid: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12),
            GridItem(.flexible(), spacing: 12)
        ], spacing: 12) {
            powerSourceTile
            batteryTile
            daemonTile
            screenSaverTile
        }
    }

    private var powerSourceTile: some View {
        let isPlugged = snapshot?.isPluggedIn ?? false
        let titleText = snapshot?.source ?? "正在读取"
        let icon = snapshot == nil ? "powerplug" : (isPlugged ? "powerplug.fill" : "bolt.batteryblock.fill")
        let iconColor: Color = snapshot == nil ? .secondary : (isPlugged ? accent : AppTheme.warning(for: scheme))
        let detail: String = {
            guard let snap = snapshot else { return "采集电源来源中" }
            if snap.isPluggedIn {
                return snap.activeProfile["lowpowermode"] == 1 ? "外接供电 · 低电量模式开" : "已连接外部电源"
            }
            if snap.source == "电池供电" {
                return "注意电池电量与散热"
            }
            return "未识别电源适配器"
        }()
        return metricTile(title: "当前供电", icon: icon, iconColor: iconColor, value: titleText, detail: detail)
    }

    private var batteryTile: some View {
        let hasBattery = snapshot?.hasBattery ?? true
        let percent = snapshot?.batteryPercent
        let isCharging = snapshot?.isCharging ?? false
        let icon = hasBattery ? AppTheme.batterySymbol(percent: percent, isCharging: isCharging) : "desktopcomputer"
        let iconColor = hasBattery
            ? AppTheme.batteryColor(percent: percent, isCharging: isCharging, scheme: scheme)
            : accent
        let value = hasBattery ? (percent.map { "\($0)%" } ?? "—") : "桌面 Mac"
        let detail: String = {
            guard let snap = snapshot else { return "正在读取" }
            if !snap.hasBattery { return "持续外接电源运行" }
            if let time = snap.batteryTimeRemaining {
                return time
            }
            return snap.batteryState
        }()
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text("电池状态")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            if hasBattery, let p = percent {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(AppTheme.subtleFill(for: scheme))
                        Capsule()
                            .fill(iconColor)
                            .frame(width: max(4, geo.size.width * CGFloat(min(max(p, 0), 100)) / 100.0))
                    }
                }
                .frame(height: 4)
            }
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(detail)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard(cornerRadius: 13)
    }

    private var daemonTile: some View {
        let (value, detail, icon, color): (String, String, String, Color) = {
            guard let snap = snapshot else {
                return ("读取中", "检查 LaunchDaemon", "gearshape", .secondary)
            }
            if snap.daemonLoaded {
                if let code = snap.daemonLastExitCode, code != 0 {
                    return ("运行异常", "上次退出码 \(code)", "exclamationmark.triangle.fill", AppTheme.danger(for: scheme))
                }
                if !snap.screenSaverGuardInstalled {
                    return ("旧版守护", "缺少自动屏保联动", "arrow.triangle.2.circlepath.circle", AppTheme.warning(for: scheme))
                }
                return ("运行正常", "每 15 秒自动核对", "checkmark.shield.fill", AppTheme.healthy(for: scheme))
            }
            if snap.daemonInstalled {
                return ("未加载", "配置文件存在但未启动", "pause.circle.fill", AppTheme.warning(for: scheme))
            }
            return ("未启用", "开启防睡眠时自动安装", "moon.circle", .secondary)
        }()
        return metricTile(title: "后台守护", icon: icon, iconColor: color, value: value, detail: detail)
    }

    private var screenSaverTile: some View {
        let seconds = snapshot?.screenSaverIdleSeconds
        let value = ScreenSaverSettings.description(seconds)
        let (detail, color): (String, Color) = {
            guard let snap = snapshot else { return ("正在读取", .secondary) }
            if snap.mode == .keepAwake {
                return ("与防睡眠联动一致", AppTheme.healthy(for: scheme))
            }
            if snap.mode == .partial && seconds != 0 {
                return ("防睡眠状态下未设为永不", AppTheme.warning(for: scheme))
            }
            if seconds == ScreenSaverSettings.defaultSeconds {
                return ("符合正常睡眠默认策略", accent)
            }
            if seconds == 0 {
                return ("已手动设为永不启动", .secondary)
            }
            return ("正常恢复时将设为 20 分钟", .secondary)
        }()
        return metricTile(title: "自动屏保", icon: "display", iconColor: color, value: value, detail: detail,
                          valueAccessibilityId: "screenSaverIdleTime")
    }

    private func metricTile(title: String, icon: String, iconColor: Color, value: String, detail: String,
                            valueAccessibilityId: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(iconColor)
                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityIdentifier(valueAccessibilityId ?? title)
            Spacer(minLength: 0)
            Text(detail)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .help(detail)
        }
        .padding(14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surfaceCard(cornerRadius: 13)
    }

    // MARK: - Policy Matrix Card

    private var policyCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("电源与远程保活策略", systemImage: "slider.horizontal.3")
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                if let snap = snapshot {
                    Text(snap.sleepDisabled == 1 ? "SleepDisabled = 1（已锁止睡眠）" : "SleepDisabled = 0（允许睡眠）")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(snap.sleepDisabled == 1 ? accent : .secondary)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 10) {
                GridRow {
                    Text("供电配置")
                    Text("系统睡眠")
                    Text("显示器睡眠")
                    Text("磁盘睡眠")
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)

                Divider().gridCellColumns(4).opacity(0.6)

                policyRow(title: "插电 (AC)",
                          isActive: snapshot?.isPluggedIn == true || snapshot?.hasBattery == false,
                          values: snapshot?.ac)

                if snapshot?.hasBattery != false {
                    policyRow(title: "电池 (Battery)",
                              isActive: snapshot?.isPluggedIn == false && snapshot?.hasBattery == true,
                              values: snapshot?.battery)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Remote SSH / Wake Capabilities Row
            if let snap = snapshot {
                Divider().opacity(0.6)
                let profile = snap.activeProfile
                VStack(alignment: .leading, spacing: 10) {
                    Text("当前供电配置下的远程保活特性")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        capabilityChip("网络唤醒", enabled: profile["womp"] == 1)
                        capabilityChip("TCP 保活", enabled: profile["tcpkeepalive"] == 1)
                        capabilityChip("终端防睡眠", enabled: profile["ttyskeepawake"] == 1)
                        capabilityChip("Power Nap", enabled: profile["powernap"] == 1)
                        if let lpm = profile["lowpowermode"] {
                            capabilityChip("低电量模式", enabled: lpm == 1, activeColor: AppTheme.warning(for: scheme))
                        }
                        Spacer(minLength: 0)
                    }
                }

                // Active sleep prevention assertions from pmset -g
                let allPreventers = Array(NSOrderedSet(array: snap.sleepPreventers + snap.displaySleepPreventers)) as? [String] ?? []
                if !allPreventers.isEmpty {
                    Divider().opacity(0.6)
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .padding(.top, 2)
                        Text("当前正在阻止睡眠的进程：\(allPreventers.joined(separator: "、"))")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 14)
    }

    private func policyRow(title: String, isActive: Bool, values: [String: Int]?) -> some View {
        GridRow {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                if isActive {
                    Text("当前")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(accent.opacity(0.14), in: Capsule())
                }
            }
            policyValueBadge(values?["sleep"])
            policyValueBadge(values?["displaysleep"])
            policyValueBadge(values?["disksleep"])
        }
    }

    private func policyValueBadge(_ value: Int?) -> some View {
        let text = PowerSnapshot.minutes(value)
        let isNever = value == 0
        return Text(text)
            .font(.system(size: 12, weight: isNever ? .semibold : .regular).monospacedDigit())
            .foregroundStyle(isNever ? accent : .primary)
            .padding(.horizontal, isNever ? 8 : 0)
            .padding(.vertical, isNever ? 2 : 0)
            .background(isNever ? accent.opacity(0.11) : Color.clear, in: Capsule())
    }

    private func capabilityChip(_ name: String, enabled: Bool, activeColor: Color? = nil) -> some View {
        let color = enabled ? (activeColor ?? AppTheme.healthy(for: scheme)) : Color.secondary
        return HStack(spacing: 5) {
            Circle()
                .fill(enabled ? color : Color.secondary.opacity(0.45))
                .frame(width: 6, height: 6)
            Text("\(name) \(enabled ? "开" : "关")")
                .font(.system(size: 11, weight: enabled ? .medium : .regular))
                .foregroundStyle(enabled ? .primary : .secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(AppTheme.subtleFill(for: scheme), in: Capsule())
    }

    // MARK: - Quick Settings & Passwordless Card

    private var preferencesCard: some View {
        let pwStatus = snapshot?.passwordlessStatus ?? .notInstalled
        return VStack(alignment: .leading, spacing: 14) {
            Label("快捷体验与系统权限", systemImage: "key.shield.fill")
                .font(.system(size: 13.5, weight: .semibold))

            // Row 1: Passwordless switching
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text("免密切换防睡眠")
                            .font(.system(size: 13, weight: .medium))
                        StatusPill(pwStatus.badgeText,
                                   color: pwStatus.isEnabled
                                       ? (pwStatus.needsUpdate ? AppTheme.warning(for: scheme) : AppTheme.healthy(for: scheme))
                                       : (pwStatus == .insecure ? AppTheme.danger(for: scheme) : .secondary))
                        Button {
                            model.showPasswordlessInfo.toggle()
                        } label: {
                            Image(systemName: "questionmark.circle")
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .popover(isPresented: $model.showPasswordlessInfo, arrowEdge: .top) {
                            passwordlessInfoPopover
                        }
                    }
                    Text(pwStatus.detailText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 10)

                if pwStatus.isEnabled {
                    if pwStatus.needsUpdate {
                        Button("更新免密组件") {
                            model.installOrUpdatePasswordless()
                        }
                        .buttonStyle(PrimaryActionButtonStyle(tintColor: AppTheme.warning(for: scheme), compact: true))
                        .disabled(model.isBusy)
                    }
                    Button("停用免密") {
                        model.removePasswordless()
                    }
                    .buttonStyle(SecondaryActionButtonStyle(compact: true))
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("disablePasswordless")
                } else {
                    Button(pwStatus == .insecure ? "修复并启用免密" : "启用免密切换") {
                        model.installOrUpdatePasswordless()
                    }
                    .buttonStyle(PrimaryActionButtonStyle(compact: true))
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("enablePasswordless")
                }
            }

            Divider().opacity(0.6)

            // Row 2: Launch at Login
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("登录 macOS 时自动启动")
                        .font(.system(size: 13, weight: .medium))
                    Text("开机后自动常驻菜单栏，随时一键查看或切换电源状态。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surfaceCard(cornerRadius: 14)
    }

    private var passwordlessInfoPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("免密切换安全说明")
                .font(.system(size: 13, weight: .semibold))
            Text("本应用绝不保存任何系统密码。启用免密时，仅通过 macOS 管理员授权执行一次以下标准配置：")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 6) {
                Text("1. 将脚本副本安装为 root 只读目录：")
                    .font(.system(size: 11.5, weight: .medium))
                Text(PasswordlessHelper.helperDir)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                Text("2. 写入经 visudo 校验的最小权限规则：")
                    .font(.system(size: 11.5, weight: .medium))
                Text(PasswordlessHelper.sudoersPath)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Text("规则仅允许当前用户免密执行固定动作（enable / disable / check / uninstall-helper），点击「停用免密」可一键彻底删除。")
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(width: 380)
    }

    // MARK: - Diagnostics Disclosure Card

    private var diagnosticsCard: some View {
        DisclosureGroup(isExpanded: $model.showDiagnostics) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("实时系统输出（pmset / launchctl / 屏保 / 免密助手）")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        model.copyDiagnostics()
                    } label: {
                        Label("复制", systemImage: "doc.on.doc")
                    }
                    .controlSize(.small)
                    .accessibilityIdentifier("copyDiagnostics")

                    Button {
                        model.exportDiagnostics()
                    } label: {
                        Label("导出…", systemImage: "square.and.arrow.up")
                    }
                    .controlSize(.small)
                }

                ScrollView([.vertical, .horizontal]) {
                    Text(snapshot?.raw ?? "正在读取…")
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(minHeight: 160, maxHeight: 260)
                .background(AppTheme.subtleFill(for: scheme),
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(AppTheme.cardBorder(for: scheme), lineWidth: 0.75)
                )
            }
            .padding(.top, 10)
        } label: {
            Label("系统诊断信息", systemImage: "terminal")
                .font(.system(size: 13, weight: .semibold))
        }
        .padding(16)
        .surfaceCard(cornerRadius: 14)
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Image(systemName: "thermometer.medium")
                .font(.system(size: 11))
            Text("合盖运行防睡眠请保持散热")
            Text("·")
            if let time = snapshot?.capturedAt {
                Text("更新于 \(time.formatted(date: .omitted, time: .standard))")
                    .monospacedDigit()
            } else {
                Text("正在初始化")
            }
            Spacer()
            if !PasswordlessHelper.appVersion.isEmpty {
                Text("v\(PasswordlessHelper.appVersion)")
                    .monospacedDigit()
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.tertiary)
        .padding(.horizontal, 4)
    }
}

private struct FlowChipRow: View {
    let items: [String]
    let color: Color
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { item in
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 11))
                        .foregroundStyle(color)
                    Text(item)
                        .font(.system(size: 12))
                        .foregroundStyle(.primary)
                }
            }
        }
    }
}
