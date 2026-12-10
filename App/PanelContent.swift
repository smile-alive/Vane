import SwiftUI

/// Reads the monitor inside SwiftUI, so the panel redraws when a new snapshot arrives.
struct PanelContent: View {
    let monitor: ThermalMonitor
    let modes: FanModeController
    let openSettings: () -> Void

    var body: some View {
        PanelView(
            snapshot: monitor.snapshot, readsSensors: monitor.failure == nil, modes: modes,
            openSettings: openSettings)
    }
}
