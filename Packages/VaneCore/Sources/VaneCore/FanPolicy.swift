public enum FanMode: String, CaseIterable, Sendable {
    case automatic
    case full
    case custom
}

public enum FanPolicy {
    static let safetyLimit = 95.0
    static let resumeTemperature = 90.0

    static func hottest(cpu: Double?, gpu: Double?) -> Double? {
        [cpu, gpu].compactMap(\.self).max()
    }

    static func isOverheated(_ hottest: Double?, wasOverheated: Bool) -> Bool {
        guard let hottest else { return true }
        return hottest >= (wasOverheated ? resumeTemperature : safetyLimit)
    }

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

    /// 自定义模式需要转速，只能走 `setCustomSpeed`。
    public static func requestedMode(_ request: String) -> FanMode? {
        FanMode(rawValue: request).flatMap { $0 == .custom ? nil : $0 }
    }

    public static func isValidRPM(_ rpm: Double) -> Bool {
        rpm.isFinite && rpm > 0
    }
}
