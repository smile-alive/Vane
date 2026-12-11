import SwiftUI
import VaneCore

/// 显示风扇模式控制区，样式仿照控制中心的节能模式。
struct ModeSection: View {
    let modes: FanModeController

    @State private var drag = SpeedDrag()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fan Mode").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(FanMode.allCases, id: \.self) { mode in
                    let isSelected = modes.mode == mode
                    Button {
                        modes.select(mode)
                    } label: {
                        EmptyView()
                    }
                    .buttonStyle(
                        ModeButtonStyle(
                            mode: mode,
                            isSelected: isSelected,
                            speed: mode == .custom && isSelected ? SpeedReading(modes: modes, drag: drag) : nil
                        )
                    )
                }
            }
            // 选项在面板内展开，与控制中心一致，而非从开关弹出菜单。
            if modes.mode == .custom {
                SpeedSlider(modes: modes, drag: drag)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }
}
