import SwiftUI
import VaneCore

@Observable
final class SpeedDrag {
    var value: Double?

    subscript(saved saved: Double) -> Double {
        get { value ?? saved }
        set { value = newValue }
    }

    // 只在显示和保存时按 5% 取整，避免滑块在相邻档位间抖动。
    func step(saved: Double) -> Double { FanPolicy.speedStep(self[saved: saved]) }
}
