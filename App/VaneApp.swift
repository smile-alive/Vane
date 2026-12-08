import SwiftUI

@main
struct VaneApp: App {
    @State private var monitor = ThermalMonitor()
    @State private var modes = FanModeController()

    var body: some Scene {
        MenuBarExtra {
            PanelView(monitor: monitor, modes: modes)
        } label: {
            Image(systemName: menuBarSymbol)
        }
        .menuBarExtraStyle(.window)
    }

    private var menuBarSymbol: String {
        let fans = monitor.snapshot.fans
        if fans.isEmpty { return "thermometer.medium" }
        return fans.allSatisfy(\.isSystemControlled) ? "fan" : "fan.fill"
    }
}
