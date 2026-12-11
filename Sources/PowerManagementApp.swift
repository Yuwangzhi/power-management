import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow!
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var contextMenu: NSMenu!
    private let model = PowerModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        makeMainMenu()
        setupWindow()
        setupStatusItem()

        model.onUpdate = { [weak self] in
            self?.updateStatusItemAppearance()
        }
        model.start()
        showWindow()

        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(self, selector: #selector(handleBackgroundRefresh),
                             name: NSWorkspace.didWakeNotification, object: nil)
        wsCenter.addObserver(self, selector: #selector(handleBackgroundRefresh),
                             name: NSWorkspace.screensDidWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(handleBackgroundRefresh),
                                               name: NSApplication.didBecomeActiveNotification, object: nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.stop()
    }

    private func setupWindow() {
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 780, height: 790),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Power Management"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 680, height: 620)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: DashboardView(model: model))
        window.center()
        window.setFrameAutosaveName("PowerManagementMainWindow")
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = statusIcon(symbol: "power")
            button.toolTip = "Power Management · 正在读取状态"
            button.target = self
            button.action = #selector(handleStatusItemClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPopoverView(
                model: model,
                onOpenMainWindow: { [weak self] in
                    self?.popover.performClose(nil)
                    self?.showWindow()
                },
                onQuit: { [weak self] in
                    self?.quit()
                }
            )
        )

        contextMenu = NSMenu()
        rebuildContextMenu()
    }

    private func statusIcon(symbol: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Power Management")?
            .withSymbolConfiguration(config)
        image?.isTemplate = true
        return image
    }

    private func updateStatusItemAppearance() {
        let mode = model.snapshot?.mode ?? .unavailable
        statusItem.button?.image = statusIcon(symbol: mode.menuBarSymbol)
        var tooltip = "Power Management · \(mode.title)"
        if let pct = model.snapshot?.batteryPercent {
            tooltip += " · \(pct)%"
        }
        statusItem.button?.toolTip = tooltip
        rebuildContextMenu()
    }

    private func rebuildContextMenu() {
        contextMenu.removeAllItems()
        let mode = model.snapshot?.mode ?? .unavailable
        let headerText: String
        if let snap = model.snapshot {
            let battText = snap.batteryPercent.map { " · \($0)%" } ?? ""
            headerText = "\(snap.mode.title)\(battText)"
        } else {
            headerText = "正在读取状态…"
        }
        let headerItem = NSMenuItem(title: headerText, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        contextMenu.addItem(headerItem)
        contextMenu.addItem(.separator())

        let enableItem = NSMenuItem(
            title: mode == .partial ? "修复并开启防睡眠" : "开启防睡眠",
            action: #selector(enableKeepAwakeFromMenu),
            keyEquivalent: ""
        )
        enableItem.target = self
        enableItem.isEnabled = model.snapshot != nil && mode != .keepAwake && mode != .unavailable && !model.isBusy
        contextMenu.addItem(enableItem)

        let restoreItem = NSMenuItem(
            title: "恢复正常睡眠",
            action: #selector(restoreSleepFromMenu),
            keyEquivalent: ""
        )
        restoreItem.target = self
        restoreItem.isEnabled = model.snapshot != nil && mode != .unavailable && model.snapshot?.isNormalAndSynced != true && !model.isBusy
        contextMenu.addItem(restoreItem)

        contextMenu.addItem(.separator())

        let openItem = NSMenuItem(title: "打开主窗口", action: #selector(showWindow), keyEquivalent: "")
        openItem.target = self
        contextMenu.addItem(openItem)

        let refreshItem = NSMenuItem(title: "刷新状态", action: #selector(refreshStatus), keyEquivalent: "")
        refreshItem.target = self
        contextMenu.addItem(refreshItem)

        let copyItem = NSMenuItem(title: "复制诊断信息", action: #selector(copyDiagnosticsFromMenu), keyEquivalent: "")
        copyItem.target = self
        contextMenu.addItem(copyItem)

        contextMenu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出 Power Management", action: #selector(quit), keyEquivalent: "")
        quitItem.target = self
        contextMenu.addItem(quitItem)
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            popover.performClose(nil)
            rebuildContextMenu()
            statusItem.menu = contextMenu
            statusItem.button?.performClick(nil)
            statusItem.menu = nil
        } else {
            togglePopover(sender)
        }
    }

    private func togglePopover(_ button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            model.refresh(manual: false)
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func makeMainMenu() {
        let main = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Power Management")
        let aboutItem = appMenu.addItem(withTitle: "关于 Power Management", action: #selector(about), keyEquivalent: "")
        aboutItem.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "隐藏 Power Management", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "隐藏其他", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "全部显示", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let quitItem = appMenu.addItem(withTitle: "退出 Power Management", action: #selector(quit), keyEquivalent: "q")
        quitItem.target = self
        appItem.submenu = appMenu
        main.addItem(appItem)

        // Actions menu
        let actionItem = NSMenuItem()
        let actionMenu = NSMenu(title: "操作")
        let enableItem = actionMenu.addItem(withTitle: "开启防睡眠", action: #selector(enableKeepAwakeFromMenu), keyEquivalent: "1")
        enableItem.target = self
        let restoreItem = actionMenu.addItem(withTitle: "恢复正常睡眠", action: #selector(restoreSleepFromMenu), keyEquivalent: "2")
        restoreItem.target = self
        actionMenu.addItem(.separator())
        let refreshItem = actionMenu.addItem(withTitle: "刷新状态", action: #selector(refreshStatus), keyEquivalent: "r")
        refreshItem.target = self
        let copyDiagItem = actionMenu.addItem(withTitle: "复制诊断信息", action: #selector(copyDiagnosticsFromMenu), keyEquivalent: "C")
        copyDiagItem.keyEquivalentModifierMask = [.command, .shift]
        copyDiagItem.target = self
        actionItem.submenu = actionMenu
        main.addItem(actionItem)

        // Edit menu
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "复制", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        main.addItem(editItem)

        // Window menu
        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "窗口")
        windowMenu.addItem(withTitle: "关闭窗口", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: "最小化", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenu.addItem(.separator())
        let showItem = windowMenu.addItem(withTitle: "显示 Power Management", action: #selector(showWindow), keyEquivalent: "0")
        showItem.target = self
        windowItem.submenu = windowMenu
        main.addItem(windowItem)

        NSApp.mainMenu = main
        NSApp.windowsMenu = windowMenu
    }

    @objc func showWindow() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        model.refresh(manual: false)
    }

    @objc func refreshStatus() {
        model.refresh(manual: true)
    }

    @objc private func handleBackgroundRefresh() {
        model.refresh(manual: false)
    }

    @objc private func enableKeepAwakeFromMenu() {
        guard let snap = model.snapshot, snap.mode != .keepAwake, snap.mode != .unavailable else { return }
        model.changeMode(enable: true)
    }

    @objc private func restoreSleepFromMenu() {
        guard let snap = model.snapshot, snap.mode != .unavailable, !snap.isNormalAndSynced else { return }
        model.changeMode(enable: false)
    }

    @objc private func copyDiagnosticsFromMenu() {
        model.copyDiagnostics()
    }

    @objc func quit() {
        NSApp.terminate(nil)
    }

    @objc func about() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: NSAttributedString(string: "系统级电源状态、防睡眠与自动屏保管理\n支持一键免密切换 · 由 Yuwangzhi 维护"),
            .applicationName: "Power Management"
        ])
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }
}

@main
struct PowerManagementMain {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--diagnose") {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let state = PowerSnapshot.capture()
            if let data = try? encoder.encode(state) {
                print(String(decoding: data, as: UTF8.self))
            }
            exit(state.mode == .unavailable ? 1 : 0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
