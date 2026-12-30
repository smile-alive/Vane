import SwiftUI
import VaneCore

struct ModeLabel: View {
    let mode: FanMode
    /// 选中自定义模式时，图标位置显示当前速度。
    let speed: SpeedReading?

    var body: some View {
        Label {
            Text(title)
        } icon: {
            if let speed {
                speed
            } else {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium))
            }
        }
    }

    private var title: LocalizedStringKey {
        switch mode {
        case .automatic: "Automatic"
        case .full: "Full Speed"
        case .custom: "Custom"
        }
    }

    private var symbol: String {
        switch mode {
        case .automatic: "a.circle"
        case .full: "wind"
        case .custom: "slider.horizontal.3"
        }
    }
}
