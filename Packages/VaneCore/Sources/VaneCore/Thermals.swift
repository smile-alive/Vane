import Foundation
import IOKit

public struct Fan: Identifiable, Equatable, Sendable {
    public let id: Int
    /// 读不到转速时仍保留风扇，计算共同转速范围时要用到它的上下限。
    public let rpm: Double?
    let minimumRPM: Double?
    let maximumRPM: Double?
    /// `nil` 表示无法确认谁在控制风扇。
    package let isSystemControlled: Bool?

    public init(id: Int, rpm: Double?, minimumRPM: Double?, maximumRPM: Double?, isSystemControlled: Bool?) {
        self.id = id
        self.rpm = rpm
        self.minimumRPM = minimumRPM
        self.maximumRPM = maximumRPM
        self.isSystemControlled = isSystemControlled
    }

    package var limits: ClosedRange<Double>? {
        guard let minimumRPM, let maximumRPM, minimumRPM > 0, maximumRPM > minimumRPM else { return nil }
        return minimumRPM...maximumRPM
    }

    // 实测转速可能低于固件下限，进度条从零算起。
    public var fraction: Double {
        guard let rpm, let maximumRPM, maximumRPM > 0 else { return 0 }
        return min(max(rpm / maximumRPM, 0), 1)
    }
}

public enum AuxiliaryTemperature: Equatable, Sendable {
    case battery(Double)
    case systemChip(Double)
}

public struct ThermalSnapshot: Equatable, Sendable {
    public var fans: [Fan]
    public var cpu: Double?
    public var gpu: Double?
    // M4 Max 最热的核心可比平均温度高约 20 °C，过热保护用峰值。
    var cpuPeak: Double?
    var gpuPeak: Double?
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

    public var fanControl: FanControl {
        if fans.isEmpty { return .noFans }
        return fans.allSatisfy { $0.isSystemControlled == true } ? .system : .vaneOrUnknown
    }
}

public enum FanControl: Equatable, Sendable {
    case noFans
    case system
    /// 由 Vane 控制，或无法确认。
    case vaneOrUnknown
}

enum SensorSelection {
    static let plausibleRange = 10.0...110.0
    // M4 Max 上断电的 CPU 簇会用 40 °C 作为占位值。
    static let gatedPlaceholder = 40.0

    static let cpuPrefixes = ["Tp", "Te"]
    static let gpuPrefixes = ["Tg"]

    static func average(of readings: [String: Double], prefixes: [String]) -> Double? {
        let live = liveValues(readings, prefixes: prefixes)
        guard !live.isEmpty else { return nil }
        return live.reduce(0, +) / Double(live.count)
    }

    /// 超出显示范围的高温读数仍须触发过热保护。
    static func peak(of readings: [String: Double], prefixes: [String]) -> Double? {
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

    static func systemChip(from readings: [SensorReading]) -> Double? {
        let dies = readings.filter { $0.name.hasPrefix("PMU tdie") && plausibleRange.contains($0.celsius) }
        guard !dies.isEmpty else { return nil }
        return dies.map(\.celsius).reduce(0, +) / Double(dies.count)
    }
}

/// 同一实例不能并发读取。
public final class ThermalReader {
    private let smc: SMC
    private let readsAuxiliary: Bool
    private let hid: HIDTemperatureSensors?
    private var temperatureKeys: [String] = []
    // 下次采样重试读取 key 的类型，避免一次失败就永久漏掉传感器。
    private var unresolvedKeys: [String] = []

    /// helper 不需要面板上的电池和 SoC 温度，可关闭辅助读数。
    public init(readsAuxiliary: Bool = true) throws(SMCError) {
        let smc = try SMC()
        let prefixes = SensorSelection.cpuPrefixes + SensorSelection.gpuPrefixes
        self.smc = smc
        self.readsAuxiliary = readsAuxiliary
        hid = readsAuxiliary ? HIDTemperatureSensors() : nil
        // 初始化时枚举一次，避免每轮采样都扫描约 2000 个 SMC key。
        for key in smc.allKeys() where prefixes.contains(where: { key.hasPrefix($0) }) {
            classify(key)
        }
    }

    private func classify(_ key: String) {
        guard let type = try? smc.read(key).type else {
            unresolvedKeys.append(key)
            return
        }
        if type == "flt " { temperatureKeys.append(key) }
    }

    public func snapshot() -> ThermalSnapshot {
        if !unresolvedKeys.isEmpty {
            let pending = unresolvedKeys
            unresolvedKeys = []
            pending.forEach(classify)
        }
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
            auxiliary: readsAuxiliary ? auxiliary() : nil
        )
    }

    private func fans() -> [Fan] {
        let count = Int(smc.number("FNum") ?? 0)
        return (0..<count).map { index in
            let mode = FanWriter.modeKeyCandidates(fan: index).lazy.compactMap { self.smc.number($0) }.first
            return Fan(
                id: index,
                rpm: smc.number("F\(index)Ac"),
                minimumRPM: smc.number("F\(index)Mn"),
                maximumRPM: smc.number("F\(index)Mx"),
                isSystemControlled: mode.map { $0 == 0 }
            )
        }
    }

    private func auxiliary() -> AuxiliaryTemperature? {
        if let battery = Self.batteryTemperature() {
            return .battery(battery)
        }
        return hid.flatMap { SensorSelection.systemChip(from: $0.read()) }.map(AuxiliaryTemperature.systemChip)
    }

    // AppleSmartBattery 以 0.01 °C 为单位上报温度。
    private static func batteryTemperature() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        let value = IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)
        guard let centi = value?.takeRetainedValue() as? Int else { return nil }
        return Double(centi) / 100
    }
}
