import SwiftUI

struct SpeedSlider: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // 指定 step 会让 macOS 画出每一档的刻度。
        Slider(
            value: Binding(get: { drag.value ?? modes.customSpeed }, set: { drag.value = $0 }),
            in: 0...1
        ) {
            Text("Fan Speed")
        } onEditingChanged: { editing in
            guard !editing, drag.value != nil else { return }
            // 在松手时读取档位，避免闭包捕获拖动开始时的值。
            modes.setCustomSpeed(drag.step(saved: modes.customSpeed))
            drag.value = nil
        }
        .labelsHidden()
        .accessibilityValue(Text(drag.step(saved: modes.customSpeed), format: .percent.precision(.fractionLength(0))))
    }
}
