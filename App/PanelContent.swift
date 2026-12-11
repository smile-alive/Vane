import SwiftUI

/// 在 SwiftUI 视图内读取 monitor，使新快照到达时面板自动重绘。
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
