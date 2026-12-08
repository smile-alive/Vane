import AppKit
import SwiftUI

@main
struct VaneApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Settings {
            SettingsView(loginItem: delegate.loginItem)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let loginItem = LoginItem()
    private let monitor: ThermalMonitor
    private let modes: FanModeController
    private var statusItem: StatusItemController?

    override init() {
        let monitor = ThermalMonitor()
        self.monitor = monitor
        modes = FanModeController(speedRange: { monitor.snapshot.fans.commonSpeedRange })
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = StatusItemController(monitor: monitor, modes: modes)
    }
}
