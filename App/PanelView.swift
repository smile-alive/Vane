import IOKit
import SwiftUI
import VaneCore

/// 渲染菜单栏面板，展示风扇、温度、风扇模式和应用操作。
/// 直接接收读数值，预览无需硬件即可展示任意数量的风扇。
struct PanelView: View {
    /// 面板宽度。风扇卡片和模式按钮的排布都按这个宽度设计。
    static let width: CGFloat = 300

    let snapshot: ThermalSnapshot
    let readsSensors: Bool
    let modes: FanModeController
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if readsSensors {
                FanSection(fans: snapshot.fans)
                TemperatureRow(snapshot: snapshot)
                if !snapshot.fans.isEmpty {
                    ModeSection(modes: modes)
                }
            } else {
                Text("Can't read sensors")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            // 将应用操作放在底部分隔线下方，与 Wi-Fi、蓝牙等系统面板一致。
            Divider()
                .padding(.horizontal, 6)
            VStack(spacing: 0) {
                MenuRow(title: "Settings…", shortcut: ",", action: openSettings)
                MenuRow(title: "Quit", shortcut: "q") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: Self.width)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(verbatim: "Vane")
                .font(.headline)
            Spacer()
            if let name = MacModel.name {
                Text(verbatim: name)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 6)
    }
}

#if DEBUG
    @MainActor
    private func previewPanel(fans count: Int) -> some View {
        let speeds: [Double] = [1488, 1483, 2210, 1975, 3020]
        let snapshot = ThermalSnapshot(
            fans: (0..<count).map {
                Fan(id: $0, rpm: speeds[$0], minimumRPM: 1000, maximumRPM: 3625, isSystemControlled: true)
            },
            cpu: 36, gpu: 35, auxiliary: .systemChip(33))
        let modes = FanModeController(helper: HelperConnection(), speedRange: { nil })
        return PanelView(snapshot: snapshot, readsSensors: true, modes: modes, openSettings: {})
            .background { GlassBackground() }
    }

    #Preview("No fans") { previewPanel(fans: 0) }
    #Preview("1 fan") { previewPanel(fans: 1) }
    #Preview("2 fans") { previewPanel(fans: 2) }
    #Preview("3 fans") { previewPanel(fans: 3) }
    #Preview("5 fans") { previewPanel(fans: 5) }
#endif
