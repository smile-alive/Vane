import SwiftUI

@MainActor @Observable
final class SpeedDrag {
    var value: Double?

    // 只在显示和保存时按 5% 取整，避免滑块在相邻档位间抖动。
    func step(saved: Double) -> Double { ((value ?? saved) * 20).rounded() / 20 }
}
