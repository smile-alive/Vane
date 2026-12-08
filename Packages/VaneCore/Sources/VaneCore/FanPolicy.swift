/// What the user picks in the panel, in panel order.
public enum FanMode: String, CaseIterable, Sendable {
    case quiet
    /// The firmware's own thermal control.
    case automatic
    case performance
    case full
}

/// Turns a mode and the current temperatures into a fan target.
public enum FanPolicy {
    /// At or above this die temperature Vane always hands control back to macOS.
    public static let safetyLimit = 95.0

    /// Target speed for one fan, or nil to leave the fan under firmware control.
    /// Missing temperatures also return nil: Vane never drives fans blind.
    public static func target(
        for mode: FanMode, cpu: Double?, gpu: Double?, minimum: Double, maximum: Double
    ) -> Double? {
        guard mode != .automatic else { return nil }
        // GPU-heavy work can leave the CPU cool, so the hotter of the two drives the fan.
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
