# Power Management

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

原生 macOS 电源管理 App，用于一键查看和切换系统防睡眠与自动屏保策略（适合远程 SSH、长耗时编译或防合盖断连场景）。安装后按 **⌘ Space**，输入 **Power**，即可直接打开 **Power Management**。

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

- **开启防睡眠**：禁用系统、显示器和磁盘的自动睡眠，同时将当前登录用户的自动屏保设为**永不**；作用于插电和电池模式，后台服务每 15 秒核对并维持设置。
- **恢复正常睡眠**：停止并移除后台服务，恢复开启前保存的电源快照，并将自动屏保设为 **20 分钟后**。
- **刷新**（`⌘R`）：重新读取真实系统状态；窗口也会每 15 秒自动刷新。
- **诊断信息**：在窗口中展开查看或复制 `pmset` 与 `launchctl` 实际输出；「当前睡眠策略」显示实时生效的屏保时间。
- **菜单栏与后台**：关闭窗口后可从菜单栏图标或 Spotlight 再次打开；退出 App 不会停止已启用的系统防睡眠服务。

打开 App 仅只读状态；点击切换按钮时由 macOS 弹出管理员授权，取消授权不会改动任何设置，App 也不保存密码。

> **注意事项**：防睡眠会增加耗电与发热，合盖运行请保证散热；网络断开、关机或电量耗尽仍会中断远程连接。

## 卸载

1. 打开 **Power Management**，先点击**恢复正常睡眠**（移除系统后台守护服务并还原 `pmset` 与屏保设置）。
2. 退出 App 后，删除 `/Applications/Power Management.app`。

## 后台服务与命令行入口

后台守护服务与状态目录（保留既有标识以兼容旧版部署）：

```text
/usr/local/sbin/codex-power-keepawake.sh
/usr/local/sbin/screensaver-settings.sh
/Library/LaunchDaemons/com.yuwangzhi.codex-power-keepawake.plist
/Library/Application Support/com.yuwangzhi.power-management/   # root 持有 (0700)，保存开启前的 pmset 快照
```

- 重复开启不会覆盖首次保存的原始 `pmset` 快照；安装失败会尝试回滚。
- 屏保属于用户偏好，后台服务通过 `launchctl asuser` 与 `sudo -u` 在当前桌面用户上下文中读写 `com.apple.screensaver` 的当前主机 `idleTime`（不修改 root 偏好，也不改动锁屏密码策略或触发角）。屏保读取基于 Apple [CFPreferencesCopyValue](https://developer.apple.com/documentation/corefoundation/cfpreferencescopyvalue(_:_:_:_:)) / [CFPreferencesSynchronize](https://developer.apple.com/documentation/corefoundation/cfpreferencessynchronize(_:_:_:))。

命令行与诊断入口：

```sh
sudo ./install.sh
sudo ./restore-default-sleep.sh
./debug-查看电源状态.sh

# 只读 JSON 诊断（不启动窗口、不修改系统设置）
'/Applications/Power Management.app/Contents/MacOS/PowerManagement' --diagnose
pmset -g custom
pmset -g batt
launchctl print system/com.yuwangzhi.codex-power-keepawake
```

<details>
<summary>从旧版（1.0.0 或早期 AppleScript 启动器）升级说明</summary>

- 从 1.0.0 升级且当时已开启防睡眠时，新版 App 首次打开会提示“防睡眠需要修复”；点击“修复并开启防睡眠”并完成一次管理员授权即可升级后台服务并启用屏保联动。
- `toggle-keepawake.sh` 保留为兼容入口；仓库中早期的两个 `.applescript` 启动器已改为打开原生 App，日常只需使用 **Power Management**。

</details>

## 项目结构

- `Sources/`：SwiftUI 窗口、菜单栏、实时状态解析与管理员授权。
- `Resources/`：App 元数据、原始透明 PNG 图标与生成提示词（[ICON.md](Resources/ICON.md)）。
- `Tests/`、`test.sh`：供电/状态解析、路径转义、权限守卫，以及隔离环境下的屏保联动、恢复与回滚验证。
- `install.sh`、`restore-default-sleep.sh`、`power-settings.sh`、`screensaver-settings.sh`：后台服务、电源快照与屏保脚本。
- [CHANGELOG.md](CHANGELOG.md)、[VALIDATION.md](VALIDATION.md)：版本变更与实机验证记录。

[MIT License](LICENSE)。
