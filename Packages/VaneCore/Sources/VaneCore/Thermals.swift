import Foundation
import IOKit

public struct Fan: Identifiable, Equatable, Sendable {
    public let id: Int
    public let rpm: Double
    /// Nil when the firmware limit can't be read; such a fan is never driven.
    public let minimumRPM: Double?
    public let maximumRPM: Double?
    /// True while the firmware runs the fan on its own curve (mode 0).
    public let isSystemControlled: Bool

    public init(id: Int, rpm: Double, minimumRPM: Double?, maximumRPM: Double?, isSystemControlled: Bool) {
        self.id = id
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
        self.isSystemControlled = isSystemControlled
    }

    /// The firmware's speed range, or nil when either limit is missing or the pair makes no sense.
    public var limits: ClosedRange<Double>? {
        guard let minimumRPM, let maximumRPM, minimumRPM > 0, maximumRPM > minimumRPM else { return nil }
        return minimumRPM...maximumRPM
    }

    /// Share of maximum speed, 0...1. The actual speed can sit slightly below the
    /// firmware minimum (989 vs 1000 rpm measured on a Mac Studio), hence the clamp.
    public var fraction: Double {
        guard let maximumRPM, maximumRPM > 0 else { return 0 }
        return min(max(rpm / maximumRPM, 0), 1)
    }
}

/// The third temperature tile: battery on laptops, SoC die on desktops.
public enum AuxiliaryTemperature: Equatable, Sendable {
    case battery(Double)
    case systemChip(Double)
}

public struct ThermalSnapshot: Equatable, Sendable {
    public var fans: [Fan]
    /// Averages: what the panel shows.
    public var cpu: Double?
    public var gpu: Double?
    /// Hottest single sensor of each group: what fan control and the safety limit use.
    /// On M4 Max the hottest core runs about 20 °C above the average.
    public var cpuPeak: Double?
    public var gpuPeak: Double?
    public var auxiliary: AuxiliaryTemperature?

    public init(
        fans: [Fan] = [], cpu: Double? = nil, gpu: Double? = nil, cpuPeak: Double? = nil, gpuPeak: Double? = nil,
        auxiliary: AuxiliaryTemperature? = nil
    ) {
        self.fans = fans
        self.cpu = cpu
        self.gpu = gpu
        self.cpuPeak = cpuPeak
        self.gpuPeak = gpuPeak
        self.auxiliary = auxiliary
    }
}

/// Turns raw sensor readings into the values the panel shows.
public enum SensorSelection {
    static let plausibleRange = 10.0...110.0
    /// Power-gated CPU clusters report exactly 40.0 °C on M4 Max (measured idle vs load).
    static let gatedPlaceholder = 40.0

    public static let cpuPrefixes = ["Tp", "Te"]
    public static let gpuPrefixes = ["Tg"]

    /// Average of the live readings whose key starts with one of `prefixes`.
    public static func average(of readings: [String: Double], prefixes: [String]) -> Double? {
        let live = liveValues(readings, prefixes: prefixes)
        guard !live.isEmpty else { return nil }
        return live.reduce(0, +) / Double(live.count)
    }

    /// Hottest live reading whose key starts with one of `prefixes`. Unlike the average, readings above
    /// the plausible range count: for the safety limit an implausibly hot sensor is treated as hot.
    public static func peak(of readings: [String: Double], prefixes: [String]) -> Double? {
        readings.compactMap { key, value in
            prefixes.contains { key.hasPrefix($0) } && value >= plausibleRange.lowerBound && value != gatedPlaceholder
                ? value : nil
        }
        .max()
    }

    private static func liveValues(_ readings: [String: Double], prefixes: [String]) -> [Double] {
        readings.compactMap { key, value in
            prefixes.contains { key.hasPrefix($0) } && plausibleRange.contains(value) && value != gatedPlaceholder
                ? value : nil
        }
    }

    /// SoC die temperature from the HID "PMU tdie" sensors.
    public static func systemChip(from readings: [SensorReading]) -> Double? {
        let dies = readings.filter { $0.name.hasPrefix("PMU tdie") && plausibleRange.contains($0.celsius) }
        guard !dies.isEmpty else { return nil }
        return dies.map(\.celsius).reduce(0, +) / Double(dies.count)
    }
}

/// Reads fans and temperatures. Owns the hardware connections; not thread-safe.
public final class ThermalReader {
    private let smc: SMC
    private let hid: HIDTemperatureSensors?
    private let temperatureKeys: [String]

    public init() throws(SMCError) {
        let smc = try SMC()
        let prefixes = SensorSelection.cpuPrefixes + SensorSelection.gpuPrefixes
        // Discover once: enumerating ~2000 keys takes noticeably longer than reading a few dozen.
        self.smc = smc
        hid = HIDTemperatureSensors()
        temperatureKeys = smc.allKeys().filter { key in
            prefixes.contains { key.hasPrefix($0) } && (try? smc.read(key).type) == "flt "
        }
    }

    public func snapshot() -> ThermalSnapshot {
        var readings: [String: Double] = [:]
        for key in temperatureKeys {
            readings[key] = smc.number(key)
        }
        return ThermalSnapshot(
            fans: fans(),
            cpu: SensorSelection.average(of: readings, prefixes: SensorSelection.cpuPrefixes),
            gpu: SensorSelection.average(of: readings, prefixes: SensorSelection.gpuPrefixes),
            cpuPeak: SensorSelection.peak(of: readings, prefixes: SensorSelection.cpuPrefixes),
            gpuPeak: SensorSelection.peak(of: readings, prefixes: SensorSelection.gpuPrefixes),
            auxiliary: auxiliary()
        )
    }

    private func fans() -> [Fan] {
        let count = Int(smc.number("FNum") ?? 0)
        return (0..<count).compactMap { index in
            guard let rpm = smc.number("F\(index)Ac") else { return nil }
            // The mode key is "F0md" on M4 Max; older notes spell it "F0Md".
            let mode = smc.number("F\(index)md") ?? smc.number("F\(index)Md") ?? 0
            return Fan(
                id: index,
                rpm: rpm,
                minimumRPM: smc.number("F\(index)Mn"),
                maximumRPM: smc.number("F\(index)Mx"),
                isSystemControlled: mode == 0
            )
        }
    }

    private func auxiliary() -> AuxiliaryTemperature? {
        if let battery = Self.batteryTemperature() {
            return .battery(battery)
        }
        return hid.flatMap { SensorSelection.systemChip(from: $0.read()) }.map(AuxiliaryTemperature.systemChip)
    }

    /// AppleSmartBattery reports hundredths of a degree Celsius. Nil on desktops.
    private static func batteryTemperature() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)
        guard let centi = value?.takeRetainedValue() as? Int else { return nil }
        return Double(centi) / 100
    }
}
