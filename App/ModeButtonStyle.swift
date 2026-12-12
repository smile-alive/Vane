import SwiftUI
import VaneCore

/// 将风扇模式按钮绘为圆形图标加下方标题，按下时变暗，与控制中心按钮一致。
/// 选中自定义模式时，按钮内用转速读数替换图标。
struct ModeButtonStyle: ButtonStyle {
    let mode: FanMode
    let isSelected: Bool
    let speed: SpeedReading?

    func makeBody(configuration: Configuration) -> some View {
        // 三个按钮平分 `PanelView.width` 减去面板与卡片各 12 pt 内边距后的 252 pt，每个 84 pt。
        // 44 pt 圆形与控制中心模块一致，
        // 同时为最长标签 "Full Speed" 留出单行空间。
        VStack(spacing: 6) {
            glyph
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 44, height: 44)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary), in: .circle
                )
                .opacity(configuration.isPressed ? 0.6 : 1)
            Text(title).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var glyph: some View {
        if let speed {
            speed
        } else {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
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
