/// What the user picks in the panel, in panel order.
public enum FanMode: String, CaseIterable, Sendable {
    case quiet
    /// The firmware's own thermal control.
    case automatic
    case performance
    case full
    /// A fixed speed the user typed in.
    case custom
}

/// Turns a mode and the current temperatures into a fan target.
public enum FanPolicy {
    /// At or above this die temperature Vane always hands control back to macOS.
    public static let safetyLimit = 95.0

    /// Target speed for one fan, or nil to leave the fan under firmware control.
    /// Missing temperatures also return nil: Vane never drives fans blind.
    /// `customRPM` drives `.custom`.
    public static func target(
        for mode: FanMode, customRPM: Double? = nil, cpu: Double?, gpu: Double?, minimum: Double, maximum: Double
    ) -> Double? {
        guard mode != .automatic else { return nil }
        // GPU-heavy work can leave the CPU cool, so the hotter of the two drives the fan and the safety limit.
        guard let hottest = [cpu, gpu].compactMap(\.self).max(), hottest < safetyLimit else { return nil }
        switch mode {
        case .automatic:
            return nil
        case .quiet:
            return ramp(hottest, from: 60, to: 95, minimum: minimum, maximum: maximum)
        case .performance:
            return ramp(hottest, from: 40, to: 75, minimum: minimum, maximum: maximum)
        case .full:
            return maximum
        case .custom:
            // Fans differ in range; each one runs the typed speed within its own firmware limits.
            guard let customRPM, customRPM.isFinite else { return nil }
            return min(max(customRPM, minimum), maximum)
        }
    }

    /// Minimum speed up to `low` °C, maximum from `high` °C, linear in between.
    static func ramp(
        _ celsius: Double, from low: Double, to high: Double, minimum: Double, maximum: Double
    )
        -> Double
    {
        let share = min(max((celsius - low) / (high - low), 0), 1)
        return minimum + share * (maximum - minimum)
    }
}
