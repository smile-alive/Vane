import SwiftUI

/// 在选中的自定义按钮内显示转速百分比，随滑块拖动更新。
struct SpeedReading: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // 使用较小字号的百分号，使 "100%" 在 44 pt 圆形内留有边距。所支持的两种语言中百分号均位于数字后。
        let percent = Int((drag.step(saved: modes.customSpeed) * 100).rounded())
        Text("\(Text(percent, format: .number))\(Text(verbatim: "%").font(.system(size: 8, weight: .semibold)))")
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            // 禁用动画使文本原地替换，否则会继承滑块拖动动画，同时布局新旧数字并水平滑动。
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
    }
}
