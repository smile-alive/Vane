import SwiftUI

@main
struct VaneApp: App {
    @State private var monitor = ThermalMonitor()

    var body: some Scene {
        MenuBarExtra {
            PanelView(monitor: monitor)
        } label: {
            Image(systemName: monitor.snapshot.fans.isEmpty ? "thermometer.medium" : "fan")
        }
        .menuBarExtraStyle(.window)
    }
}
