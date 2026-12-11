import Foundation
import IOKit

public struct Fan: Identifiable, Equatable, Sendable {
    public let id: Int
    public let rpm: Double
    /// 固件最低转速，单位 RPM，无法读取时为 `nil`。Vane 不控制缺少上下限的风扇。
    public let minimumRPM: Double?
    public let maximumRPM: Double?
    /// 风扇处于模式 0、由固件控制时为 true。
    public let isSystemControlled: Bool

    public init(id: Int, rpm: Double, minimumRPM: Double?, maximumRPM: Double?, isSystemControlled: Bool) {
        self.id = id
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
        self.isSystemControlled = isSystemControlled
    }

    /// 返回固件转速范围；任一上下限缺失或无效时返回 `nil`。
    public var limits: ClosedRange<Double>? {
        guard let minimumRPM, let maximumRPM, minimumRPM > 0, maximumRPM > minimumRPM else { return nil }
        return minimumRPM...maximumRPM
    }

    /// 返回当前转速占 `maximumRPM` 的比例，夹紧在 `0...1`。
    /// 实测转速可能略低于固件下限，例如 Mac Studio 上 1000 RPM 下限处实测 989 RPM。
    public var fraction: Double {
        guard let maximumRPM, maximumRPM > 0 else { return 0 }
        return min(max(rpm / maximumRPM, 0), 1)
    }
}

/// 面板第三块温度卡片的数据来源。笔记本显示电池温度，台式机显示 SoC 芯片温度。
public enum AuxiliaryTemperature: Equatable, Sendable {
    case battery(Double)
    case systemChip(Double)
}

public struct ThermalSnapshot: Equatable, Sendable {
    public var fans: [Fan]
    /// 面板展示的平均温度。
    public var cpu: Double?
    public var gpu: Double?
    /// 各组中温度最高的单个传感器读数，用于风扇控制与安全上限。
    /// 在 M4 Max 上，最热核心温度约比平均值高 20 °C。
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

/// 将原始传感器读数转换为面板展示值。
public enum SensorSelection {
    static let plausibleRange = 10.0...110.0
    /// M4 Max 上断电门控 CPU 簇上报的占位值，对比待机与负载时测得为 40.0 °C。
    static let gatedPlaceholder = 40.0

    public static let cpuPrefixes = ["Tp", "Te"]
    public static let gpuPrefixes = ["Tg"]

    /// 返回键名匹配任一 `prefixes` 的有效读数平均值。
    public static func average(of readings: [String: Double], prefixes: [String]) -> Double? {
        let live = liveValues(readings, prefixes: prefixes)
        guard !live.isEmpty else { return nil }
        return live.reduce(0, +) / Double(live.count)
    }

    /// 返回键名匹配任一 `prefixes` 的最高有效读数。
    /// 与 `average` 不同，此处保留超过 `plausibleRange` 上限的值，让安全保护将极端高温视为过热。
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

    /// 返回来自 HID `"PMU tdie"` 传感器的 SoC 芯片平均温度。
    public static func systemChip(from readings: [SensorReading]) -> Double? {
        let dies = readings.filter { $0.name.hasPrefix("PMU tdie") && plausibleRange.contains($0.celsius) }
        guard !dies.isEmpty else { return nil }
        return dies.map(\.celsius).reduce(0, +) / Double(dies.count)
    }
}

/// 通过硬件连接读取风扇与温度。该类型非线程安全。
public final class ThermalReader {
    private let smc: SMC
    private let hid: HIDTemperatureSensors?
    private let temperatureKeys: [String]

    public init() throws(SMCError) {
        let smc = try SMC()
        let prefixes = SensorSelection.cpuPrefixes + SensorSelection.gpuPrefixes
        // 仅在初始化时发现一次 key，因为枚举约 2000 个 key 的耗时远高于读取几十个目标 key。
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
            // M4 Max 上的模式 key 为 "F0md"，早期芯片上为 "F0Md"。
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

    /// 从 `AppleSmartBattery` 读取电池温度，单位为 0.01 °C；台式机返回 `nil`。
    private static func batteryTemperature() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)
        guard let centi = value?.takeRetainedValue() as? Int else { return nil }
        return Double(centi) / 100
    }
}
