import AppKit
import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var model: PowerModel
    @Environment(\.colorScheme) private var scheme
    let onOpenMainWindow: () -> Void
    let onQuit: () -> Void

    private var snapshot: PowerSnapshot? { model.snapshot }
    private var mode: PowerMode { snapshot?.mode ?? .unavailable }
    private var accent: Color { AppTheme.accent(for: scheme) }
    private var modeColor: Color {
        snapshot == nil ? accent : AppTheme.color(for: mode, scheme: scheme)
    }

    private var canEnable: Bool {
        guard let snap = snapshot, !model.isBusy else { return false }
        return snap.mode != .keepAwake && snap.mode != .unavailable
    }

    private var canRestore: Bool {
        guard let snap = snapshot, !model.isBusy else { return false }
        return snap.mode != .unavailable && !snap.isNormalAndSynced
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Top Status Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(modeColor.opacity(0.16))
                        .frame(width: 36, height: 36)
                    Image(systemName: snapshot == nil ? "ellipsis.circle" : mode.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(modeColor)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(snapshot == nil ? "正在读取…" : mode.title)
                        .font(.system(size: 14.5, weight: .bold))
                    HStack(spacing: 6) {
                        if let snap = snapshot {
                            Text(snap.source)
                            if let pct = snap.batteryPercent {
                                Text("·")
                                Text("\(pct)%").monospacedDigit()
                            }
                        } else {
                            Text("Power Management")
                        }
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                }
                Spacer()
                if let snap = snapshot, snap.passwordlessStatus.isEnabled {
                    Image(systemName: "bolt.horizontal.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.healthy(for: scheme))
                        .help("已启用免密切换")
                }
            }

            // Quick Mode Toggle Buttons
            HStack(spacing: 8) {
                Button {
                    model.changeMode(enable: true)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: mode == .partial ? "wrench.and.screwdriver.fill" : "bolt.fill")
                        Text(mode == .partial ? "修复开启" : "开启防睡眠")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(PrimaryActionButtonStyle(tintColor: mode == .partial ? AppTheme.warning(for: scheme) : accent, compact: true))
                .disabled(!canEnable)

                Button {
                    model.changeMode(enable: false)
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "moon.fill")
                        Text("正常睡眠")
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(SecondaryActionButtonStyle(compact: true))
                .disabled(!canRestore)
            }

            if let busy = model.busyAction {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(busy.statusText)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            } else if let notice = model.notice {
                Text(notice.message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(accent)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Compact 2x2 Status Grid
            if let snap = snapshot {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                    miniStat("自动屏保",
                             value: ScreenSaverSettings.description(snap.screenSaverIdleSeconds),
                             icon: "display")
                    miniStat("后台守护",
                             value: snap.daemonLoaded ? ((snap.daemonLastExitCode ?? 0) == 0 ? "运行正常" : "异常") : "未启用",
                             icon: "shield.lefthalf.filled")
                    miniStat("插电睡眠",
                             value: PowerSnapshot.minutes(snap.ac["sleep"]),
                             icon: "powerplug.fill")
                    if snap.hasBattery {
                        miniStat("电池睡眠",
                                 value: PowerSnapshot.minutes(snap.battery["sleep"]),
                                 icon: AppTheme.batterySymbol(percent: snap.batteryPercent, isCharging: snap.isCharging))
                    } else {
                        miniStat("设备供电", value: "桌面 Mac", icon: "desktopcomputer")
                    }
                }
            }

            // Prompt to enable passwordless if not set up yet
            if let snap = snapshot, !snap.passwordlessStatus.isEnabled {
                Button {
                    model.installOrUpdatePasswordless()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "key.fill")
                            .font(.system(size: 11))
                        Text("启用免密切换（一次授权，以后零弹窗）")
                            .font(.system(size: 11.5, weight: .medium))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .foregroundStyle(accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
                .disabled(model.isBusy)
            }

            Divider().opacity(0.6)

            // Footer Actions
            HStack(spacing: 8) {
                Button {
                    onOpenMainWindow()
                } label: {
                    Label("打开主窗口", systemImage: "macwindow")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    model.refresh(manual: true)
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(4)
                }
                .buttonStyle(.plain)
                .help("刷新状态")
                .disabled(model.isBusy || model.isManualRefreshing)

                Button {
                    onQuit()
                } label: {
                    Text("退出")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .frame(width: 316)
        .tint(accent)
    }

    private func miniStat(_ label: String, value: String, icon: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                Text(label)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(size: 12.5, weight: .semibold).monospacedDigit())
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.subtleFill(for: scheme), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
