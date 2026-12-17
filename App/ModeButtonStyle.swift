import SwiftUI

struct ModeButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: 6) {
            configuration.label
                .labelStyle(.iconOnly)
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 44, height: 44)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary), in: .circle
                )
                .opacity(configuration.isPressed ? 0.6 : 1)
                // 速度读数不属于按钮名称，VoiceOver 只读标题。
                .accessibilityHidden(true)
            configuration.label
                .labelStyle(.titleOnly)
                .font(.caption)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
