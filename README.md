# Power Management

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

原生 macOS 电源管理 App，用于一键查看和切换系统防睡眠与自动屏保策略（适合远程 SSH、长耗时编译或防合盖断连场景）。支持**一次授权后免密切换**、**交互式菜单栏弹窗**、**实时电源变化监测**与**桌面 Mac / 笔记本自适应**。安装后按 **⌘ Space**，输入 **Power**，即可直接打开 **Power Management**。

## 安装

需要 **macOS 13+**，无第三方运行依赖。

### 方式一：下载预编译版本（推荐）

1. 前往 [Releases](https://github.com/Yuwangzhi/power-management/releases) 下载最新的通用版 ZIP（`Power-Management-*-universal.zip`，支持 Apple Silicon 与 Intel，并附 `SHA256SUMS.txt`）。
2. 解压后将 `Power Management.app` 拖入 `/Applications/`。
3. 由于发布包采用本地 ad-hoc 签名、未经过 Apple Developer ID 公证，首次打开时若系统拦截，请在「系统设置 → 隐私与安全性」中确认允许打开。

### 方式二：从源码构建

需要 Apple Command Line Tools（`xcode-select --install`）：

```sh
git clone https://github.com/Yuwangzhi/power-management.git
cd power-management
./test.sh
./build.sh --install                 # 当前 CPU 架构，安装到 /Applications 并登记 Spotlight
./build.sh --universal --install     # Apple Silicon + Intel 通用版本
./package.sh                         # 生成通用版 ZIP 与 SHA256SUMS.txt（输出到 dist/）
```

构建产物位于 `.build/Power Management.app`；更新安装前会自动将既有同名 App 压缩备份到 `~/Library/Application Support/Power Management/Backups/`。安装脚本执行 `lsregister -f` 与 `mdimport` 以便 Spotlight 识别，不会重建全盘索引。

## 日常使用

- **开启防睡眠（`⌘1`）**：禁用系统、显示器和磁盘的自动睡眠，同时将当前登录用户的自动屏保设为**永不**；作用于插电（及笔记本电池）模式，后台服务每 15 秒核对并在仅发生配置漂移时修正，避免多余磁盘写入。
- **恢复正常睡眠（`⌘2`）**：停止并移除后台服务，恢复开启前保存的电源快照，并将自动屏保设为 **20 分钟后**。
- **免密切换（一次授权，后续零弹窗）**：
  - 点击「**启用免密切换**」，或保持切换卡片中的「下次授权切换时同时启用免密切换」勾选，仅需通过 macOS 系统弹窗授权**一次**。
  - 启用后，无论从主窗口、菜单栏弹窗还是命令行切换防睡眠与正常睡眠，均**不再弹出密码输入框**。
  - App **绝不保存任何系统密码**；免密机制通过 root 只读脚本副本 + 经 `visudo -cf` 校验的最小权限 sudoers 规则实现，点击「**停用免密**」可一键彻底删除。
- **菜单栏快速控制**：
  - 菜单栏图标实时反映当前状态（防睡眠 / 正常睡眠 / 需要修复）。
  - **左键点击**打开紧凑的交互式弹窗，一键切换模式并查看电量、屏保与守护状态；**右键点击**呼出快捷菜单。
- **实时电源监测与远程保活视图**：
  - 通过 `IOKit.ps` 监听插拔电源，插拔充电器或唤醒后即时更新状态；支持优化电池充电（暂未充电）、即将充满、充放电剩余时间估算以及当前阻止睡眠的进程展示。
  - 显示当前供电模式下的网络唤醒（WoL）、TCP 保活、终端防睡眠、Power Nap 与低电量模式状态。
- **登录时自动启动**：基于 macOS 原生 `SMAppService.mainApp`，可在主窗口快捷开关。
- **诊断信息（`⌘⇧C`）**：展开查看、复制或导出 `pmset`、`launchctl`、自动屏保与免密助手状态。

> **注意事项**：防睡眠会增加耗电与发热，合盖运行请保证散热；网络断开、关机或电量耗尽仍会中断远程连接。

## 卸载

1. 打开 **Power Management**，先点击**恢复正常睡眠**（移除系统后台守护服务并还原 `pmset` 与屏保设置）。
2. 若启用了免密切换，点击**停用免密**（或手动删除 `/etc/sudoers.d/com-yuwangzhi-power-management` 与 `/Library/PrivilegedHelperTools/com.yuwangzhi.power-management/`）。
3. 退出 App 后，删除 `/Applications/Power Management.app`。

## 后台服务、免密助手与命令行入口

系统路径（保留既有后台守护标识以无缝兼容 1.x）：

```text
/usr/local/sbin/codex-power-keepawake.sh
/usr/local/sbin/screensaver-settings.sh
/Library/LaunchDaemons/com.yuwangzhi.codex-power-keepawake.plist
/Library/Application Support/com.yuwangzhi.power-management/        # root 持有 (0700)，保存开启前的 pmset 快照
/Library/PrivilegedHelperTools/com.yuwangzhi.power-management/      # 可选：root 持有 (0755)，免密切换受控助手副本
/etc/sudoers.d/com-yuwangzhi-power-management                       # 可选：0440，仅放行上述助手的 4 个固定子命令
```

- 重复开启不会覆盖首次保存的原始 `pmset` 快照；安装失败会尝试回滚。
- 屏保属于用户偏好，后台服务通过 `launchctl asuser` 与 `sudo -u` 在当前桌面用户上下文中读写 `com.apple.screensaver` 的当前主机 `idleTime`（不修改 root 偏好，也不改动锁屏密码策略或触发角）。
- 免密规则仅对当前桌面用户放行 `power-management-helper.sh` 的四个固定动作：`enable`、`disable`、`check`、`uninstall-helper`；App 调用前会检查助手目录与脚本的属主及权限（拒绝非 root 或组/全局可写路径），若规则失效会自动回退至系统管理员弹窗。

命令行与诊断入口：

```sh
sudo ./install.sh
sudo ./restore-default-sleep.sh
sudo ./setup-passwordless.sh install   # 可选：从命令行配置免密助手
sudo ./setup-passwordless.sh remove    # 可选：移除免密助手与 sudoers 规则
./toggle-keepawake.sh                  # 自动优先使用免密助手，否则弹出系统授权
./debug-查看电源状态.sh

# 只读 JSON 诊断（不启动窗口、不修改系统设置）
'/Applications/Power Management.app/Contents/MacOS/PowerManagement' --diagnose
pmset -g custom
pmset -g batt
launchctl print system/com.yuwangzhi.codex-power-keepawake
```

<details>
<summary>从旧版（1.0.0 / 1.1.0 或早期 AppleScript 启动器）升级说明</summary>

- 从 1.1.0 升级到 2.0.0 可无缝识别既有防睡眠状态；在界面中授权一次即可启用免密切换。
- 从 1.0.0 升级且当时已开启防睡眠时，App 会列出具体的不一致项并提示「修复并开启防睡眠」；点击后完成一次管理员授权即可升级后台服务并启用屏保联动。
- `toggle-keepawake.sh` 保留为兼容入口并支持自动免密调用；仓库中早期的两个 `.applescript` 启动器已改为打开原生 App。

</details>

## 项目结构

- `Sources/`：模块化 SwiftUI / AppKit 源码（`PowerCore.swift`、`PowerModel.swift`、`Theme.swift`、`DashboardView.swift`、`MenuBarPopoverView.swift`、`PowerManagementApp.swift`）。
- `Resources/`：App 元数据、原始透明 PNG 图标与生成提示词（[ICON.md](Resources/ICON.md)）。
- `Tests/`、`test.sh`：核心状态解析、桌面 Mac、电池状态、免密助手权限校验、隔离环境脚本与回滚验证。
- `install.sh`、`restore-default-sleep.sh`、`power-settings.sh`、`codex-power-keepawake.sh`、`screensaver-settings.sh`、`power-management-helper.sh`、`setup-passwordless.sh`：后台服务、电源快照、屏保与免密助手脚本。
- [CHANGELOG.md](CHANGELOG.md)、[VALIDATION.md](VALIDATION.md)：版本变更与实机验证记录。

[MIT License](LICENSE)。
