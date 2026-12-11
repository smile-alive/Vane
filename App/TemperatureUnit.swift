import Foundation

/// 设置中选定的温度单位。应用内部按摄氏度存储，仅在显示时转换。
enum TemperatureUnit: String, CaseIterable {
    case system
    case celsius
    case fahrenheit

    static let storageKey = "temperatureUnit"

    var unit: UnitTemperature {
        switch self {
        case .system: UnitTemperature(forLocale: .current, usage: .weather)
        case .celsius: .celsius
        case .fahrenheit: .fahrenheit
        }
    }

    /// 格式化摄氏温度，`hidesScale` 为 true 时返回 "45°"，否则返回 "45°C"。
    func format(_ celsius: Double?, hidesScale: Bool = false) -> String {
        guard let celsius else { return "--" }
        return Measurement(value: celsius, unit: UnitTemperature.celsius)
            .converted(to: unit)
            .formatted(
                .measurement(
                    width: .narrow, usage: .asProvided, hidesScaleName: hidesScale,
                    numberFormatStyle: .number.precision(.fractionLength(0))))
    }
}
