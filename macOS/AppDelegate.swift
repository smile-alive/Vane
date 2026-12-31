import AppKit
import VaneCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let monitor: ThermalMonitor
    private let modes: FanModeController
    private let settings = SettingsWindowController(loginItem: LoginItem())
    private var statusItem: StatusItemController?

    override init() {
        let monitor = ThermalMonitor()
        self.monitor = monitor
        modes = FanModeController(
            helper: HelperConnection(), speedRange: { FanPolicy.commonSpeedRange(of: monitor.snapshot.fans) },
            hasManualFans: { monitor.snapshot.fanControl == .vaneOrUnknown })
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = mainMenu()
        statusItem = StatusItemController(monitor: monitor, modes: modes) { [weak self] in self?.showSettings() }
        modes.restoreSavedMode()
    }

    // 退出前等风扇交还。helper 卡死时要等重新注册完成，约 1 分钟。
    // 不要在 Task 里调用 terminate，等待期间主线程的其他任务不会执行，App 会卡死。
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard modes.needsHandBack else { return .terminateNow }
        modes.handBack { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // 用户隐藏菜单栏图标后，仍可从 Finder 重新打开 Vane 进入设置。
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func showSettings() {
        settings.show()
    }

    // 菜单栏应用也需要主菜单来响应设置窗口的快捷键。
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
