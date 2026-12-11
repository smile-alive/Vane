import AppKit
import VaneCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor: ThermalMonitor
    private let modes: FanModeController
    private let settings = SettingsWindowController(loginItem: LoginItem())
    private var statusItem: StatusItemController?

    override init() {
        let monitor = ThermalMonitor()
        self.monitor = monitor
        modes = FanModeController(
            helper: HelperConnection(), speedRange: { FanPolicy.commonSpeedRange(of: monitor.snapshot.fans) })
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        statusItem = StatusItemController(monitor: monitor, modes: modes) { [weak self] in self?.showSettings() }
        modes.restoreSavedMode()
    }

    /// 从 Finder 或 Spotlight 再次打开 Vane 时显示设置窗口。
    /// 人机界面指南要求保留不依赖菜单栏图标的入口，因为用户可能隐藏该图标。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func showSettings() {
        settings.show()
    }

    /// 构建隐藏的主菜单，因为 Vane 没有 Dock 图标和独立菜单栏。
    /// 设置窗口激活时支持 Command-Comma、Command-W 和 Command-Q 快捷键。
    private func mainMenu() -> NSMenu {
        let appMenu = NSMenu()
        let settingsItem = appMenu.addItem(
            withTitle: String(localized: "Settings…"), action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(
            withTitle: String(localized: "Close"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(
            withTitle: String(localized: "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        let menu = NSMenu()
        menu.addItem(appItem)
        return menu
    }
}
