import SwiftUI

/// 自定义模式激活时在模式按钮下方显示滑块，自定义按钮内显示当前百分比。
/// 拖动期间显示值跟随滑块更新，拖动结束后向 helper 发送一次更新。
struct SpeedSlider: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // 不传入 `step:`，避免 macOS 在每个步进处绘制刻度线。
        Slider(
            value: Binding(get: { drag.value ?? modes.customSpeed }, set: { drag.value = $0 }),
            in: 0...1
        ) {
            Text("Fan Speed")
        } onEditingChanged: { editing in
            guard !editing, drag.value != nil else { return }
            // 在此处而非 `body` 中读取档位。滑块会持有拖动开始时捕获的闭包，
            // 若在 `body` 中捕获值，结束时会保存起始转速并重置滑块。
            modes.setCustomSpeed(drag.step(saved: modes.customSpeed))
            drag.value = nil
        }
        .labelsHidden()
        .accessibilityValue(Text(drag.step(saved: modes.customSpeed), format: .percent.precision(.fractionLength(0))))
    }
}
