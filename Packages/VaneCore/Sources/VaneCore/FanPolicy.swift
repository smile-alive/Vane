/// What the user picks in the panel, in panel order. There are no temperature curves: measured on a Mac
/// Studio (M4 Max), the firmware holds the fans at their minimum up to at least 75 °C under full CPU load,
/// so a quieter curve can't be quieter and a faster one only adds noise. More airflow is the custom speed.
public enum FanMode: String, CaseIterable, Sendable {
    /// The firmware's own thermal control.
    case automatic
    case full
    /// A fixed speed the user sets with the panel's slider.
    case custom
}

/// Turns a mode and the current temperatures into a fan target.
public enum FanPolicy {
    /// At or above this die temperature Vane always hands control back to macOS.
    public static let safetyLimit = 95.0
    /// After the safety limit trips, Vane takes the fans back only below this temperature, so a fan
    /// held near the limit doesn't flip between Vane and the firmware every few seconds.
    public static let resumeTemperature = 90.0

    /// GPU-heavy work can leave the CPU cool, so the hotter of the two drives the fan and the safety limit.
    public static func hottest(cpu: Double?, gpu: Double?) -> Double? {
        [cpu, gpu].compactMap(\.self).max()
    }

    /// Whether the fans stay with the firmware for heat: tripped at `safetyLimit`, cleared below
    /// `resumeTemperature`. Missing temperatures count as overheated: Vane never drives fans blind.
    public static func isOverheated(_ hottest: Double?, wasOverheated: Bool) -> Bool {
        guard let hottest else { return true }
        return hottest >= (wasOverheated ? resumeTemperature : safetyLimit)
    }

    /// Target speed for one fan, or nil to leave the fan under firmware control.
    /// Missing temperatures also return nil: Vane never drives fans blind.
    /// `customRPM` drives `.custom`.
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
            // Fans differ in range; each one runs the typed speed within its own firmware limits.
            guard let customRPM, customRPM.isFinite else { return nil }
            return min(max(customRPM, minimum), maximum)
        }
    }

    /// The speeds every fan supports, so one custom speed is one each fan really runs at.
    /// Nil when a fan's limits are unknown or the ranges don't overlap.
    public static func commonSpeedRange(of fans: [Fan]) -> ClosedRange<Double>? {
        let limits = fans.compactMap(\.limits)
        guard !limits.isEmpty, limits.count == fans.count,
            let low = limits.map(\.lowerBound).max(), let high = limits.map(\.upperBound).min(), low < high
        else { return nil }
        return low...high
    }

    /// The custom speed for `share` of `range`: 0 is the slowest speed every fan supports, 1 the fastest.
    public static func customRPM(share: Double, in range: ClosedRange<Double>) -> Double {
        range.lowerBound + min(max(share, 0), 1) * (range.upperBound - range.lowerBound)
    }
}
