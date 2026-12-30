import Foundation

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
