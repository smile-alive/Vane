public enum FanMode: String, CaseIterable, Sendable {
    case automatic
    case full
    case custom
}

public enum FanPolicy {
    /// 芯片温度达到此值时，Vane 将风扇交还 macOS。
    static let safetyLimit = 95.0
    /// 温度降到此值以下才重新接管，避免在临界点反复切换。
    static let resumeTemperature = 90.0

    static func hottest(cpu: Double?, gpu: Double?) -> Double? {
        [cpu, gpu].compactMap(\.self).max()
    }

    /// 没有有效温度读数时按过热处理。
    static func isOverheated(_ hottest: Double?, wasOverheated: Bool) -> Bool {
        guard let hottest else { return true }
        return hottest >= (wasOverheated ? resumeTemperature : safetyLimit)
    }

    /// 返回 `nil` 表示由固件控制。
    static func target(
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
            guard let customRPM, customRPM.isFinite else { return nil }
            return min(max(customRPM, minimum), maximum)
        }
    }

    public static func commonSpeedRange(of fans: [Fan]) -> ClosedRange<Double>? {
        let limits = fans.compactMap(\.limits)
        guard !limits.isEmpty, limits.count == fans.count,
            let low = limits.map(\.lowerBound).max(), let high = limits.map(\.upperBound).min(), low < high
        else { return nil }
        return low...high
    }

    public static func customRPM(share: Double, in range: ClosedRange<Double>) -> Double {
        range.lowerBound + min(max(share, 0), 1) * (range.upperBound - range.lowerBound)
    }

    public static func speedStep(_ share: Double) -> Double {
        (share * 20).rounded() / 20
    }

    /// `setMode` 收到的字符串。自定义模式需要转速，只能走 `setCustomSpeed`。
    public static func requestedMode(_ request: String) -> FanMode? {
        FanMode(rawValue: request).flatMap { $0 == .custom ? nil : $0 }
    }

    public static func isValidRPM(_ rpm: Double) -> Bool {
        rpm.isFinite && rpm > 0
    }
}
