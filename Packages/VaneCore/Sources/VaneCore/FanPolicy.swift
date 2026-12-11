/// 按面板显示顺序排列的风扇控制模式。Vane 不设温度曲线。在 M4 Max Mac Studio 上，
/// CPU 满载到至少 75 °C 时固件仍将风扇维持在最低转速，更低曲线无法突破下限，
/// 更高曲线只会增加噪音；需要额外散热时使用 `.custom`。
public enum FanMode: String, CaseIterable, Sendable {
    /// 由固件自动控制风扇。
    case automatic
    case full
    /// 按面板滑块设定的固定转速运行风扇。
    case custom
}

/// 根据当前模式与温度计算目标风扇转速。
public enum FanPolicy {
    /// 芯片温度达到或超过该值时，Vane 一律将风扇交还 macOS 控制。
    public static let safetyLimit = 95.0
    /// 触发安全上限后，仅当温度回落至该值以下 Vane 才重新接管，避免风扇在阈值附近频繁来回切换。
    public static let resumeTemperature = 90.0

    /// GPU 高负载时 CPU 可能仍较低温，因此取两者中的较高值驱动风扇与安全保护。
    public static func hottest(cpu: Double?, gpu: Double?) -> Double? {
        [cpu, gpu].compactMap(\.self).max()
    }

    /// 判断是否因过热而交由固件接管。达到 `safetyLimit` 时触发，降至 `resumeTemperature` 以下时解除。
    /// 缺少温度读数时按过热处理，Vane 不在无温度数据时控制风扇。
    public static func isOverheated(_ hottest: Double?, wasOverheated: Bool) -> Bool {
        guard let hottest else { return true }
        return hottest >= (wasOverheated ? resumeTemperature : safetyLimit)
    }

    /// 计算单个风扇的目标转速，返回 `nil` 表示交由固件控制。
    /// 缺少温度读数时返回 `nil`，Vane 不在无温度数据时控制风扇。`.custom` 模式下使用 `customRPM`。
    public static func target(
        for mode: FanMode, customRPM: Double? = nil, cpu: Double?, gpu: Double?, minimum: Double, maximum: Double
    ) -> Double? {
        guard mode != .automatic else { return nil }
        guard let hottest = hottest(cpu: cpu, gpu: gpu), hottest < safetyLimit else { return nil }
        switch mode {
        case .automatic:
            return nil
        case .full:
            return maximum
        case .custom:
            // 各风扇转速范围可能不同，分别夹紧在各自的固件上下限内。
            guard let customRPM, customRPM.isFinite else { return nil }
            return min(max(customRPM, minimum), maximum)
        }
    }

    /// 返回所有风扇转速范围的交集，使单一自定义转速适用于全部风扇。
    /// 若任一风扇缺少上下限或范围无交集，则返回 `nil`。
    public static func commonSpeedRange(of fans: [Fan]) -> ClosedRange<Double>? {
        let limits = fans.compactMap(\.limits)
        guard !limits.isEmpty, limits.count == fans.count,
            let low = limits.map(\.lowerBound).max(), let high = limits.map(\.upperBound).min(), low < high
        else { return nil }
        return low...high
    }

    /// 将 `0...1` 的归一化比例 `share` 映射到 `range` 内的转速，0 对应最低转速，1 对应最高转速。
    public static func customRPM(share: Double, in range: ClosedRange<Double>) -> Double {
        range.lowerBound + min(max(share, 0), 1) * (range.upperBound - range.lowerBound)
    }
}
