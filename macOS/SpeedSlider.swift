import SwiftUI

struct SpeedSlider: View {
    let modes: FanModeController
    @Bindable var drag: SpeedDrag

    var body: some View {
        // 指定 step 会让 macOS 画出每一档的刻度。
        Slider(value: $drag[saved: modes.customSpeed], in: 0...1) {
            Text("Fan Speed")
        } onEditingChanged: { editing in
            guard !editing, drag.value != nil else { return }
            // 在松手时读取档位，避免闭包捕获拖动开始时的值。
            modes.setCustomSpeed(drag.step(saved: modes.customSpeed))
            drag.value = nil
        }
        // 拖动途中滑块被移除时收不到松手回调，残留值会盖过已保存的速度。
        .onAppear { drag.value = nil }
        .labelsHidden()
        .accessibilityValue(Text(drag.step(saved: modes.customSpeed), format: .percent.precision(.fractionLength(0))))
    }
}
