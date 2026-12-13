import SwiftUI

struct SpeedReading: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // 手动拼接百分号只适用于百分号在数字后面的语言。
        let percent = Int((drag.step(saved: modes.customSpeed) * 100).rounded())
        Text("\(Text(percent, format: .number))\(Text(verbatim: "%").font(.system(size: 8, weight: .semibold)))")
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            // 避免数字继承滑块动画而横向滑动。
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
    }
}
