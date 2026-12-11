import SwiftUI

/// 拖动滑块期间保存当前值，非拖动状态为 `nil`。
/// 滑块与自定义按钮共享该可观察对象，拖动时只重绘这两个视图，不重绘整个区块。
@MainActor @Observable
final class SpeedDrag {
    var value: Double?

    /// 将当前或已保存的转速按 5% 步进取整。仅对显示和保存的值吸附，
    /// 拖动中途吸附滑块会导致指针卡顿并在相邻档位间闪烁。
    func step(saved: Double) -> Double { ((value ?? saved) * 20).rounded() / 20 }
}
