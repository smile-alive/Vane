import SwiftUI

/// 在风扇转速范围内展示当前转速，样式仿照控制中心的音量与亮度条。
/// 采用灰底白条，因为带色调的 `ProgressView` 在玻璃材质上对比度不足。
struct SpeedBar: View {
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(.fill.secondary)
            .overlay {
                LeadingFill(fraction: fraction) {
                    Capsule().fill(.white)
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : .smooth, value: fraction)
            .accessibilityElement()
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}
