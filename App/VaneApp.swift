import AppKit
import VaneCore

// AppKit lifecycle rather than a SwiftUI App: SwiftUI opens its Settings scene only from inside a view, and
// reopening Vane from Finder (the only way in when the menu bar icon is hidden) has to open it from here.
@main
@MainActor
enum VaneMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication holds its delegate weakly; run() returns only at quit.
        withExtendedLifetime(delegate) { app.run() }
    }
}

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

    /// Opening Vane again, from Finder or Spotlight, shows Settings: the HIG asks for a way in that doesn't
    /// depend on the menu bar icon, which the user can hide.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    @objc private func showSettings() {
        settings.show()
    }

    /// Never shown (Vane has no Dock icon or menu bar of its own), but it carries the standard key equivalents
    /// while the Settings window is key: ⌘, ⌘W and ⌘Q.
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
