import CSensors
import Foundation

public struct SensorReading: Equatable, Sendable {
    public let name: String
    public let celsius: Double

    public init(name: String, celsius: Double) {
        self.name = name
        self.celsius = celsius
    }
}

public final class HIDTemperatureSensors {
    private let client: CFTypeRef

    public init?() {
        guard let client = vane_hid_open() else { return nil }
        self.client = client
    }

    public func read() -> [SensorReading] {
        let entries = vane_hid_copy_temperatures(client) as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, let celsius = entry["value"] as? Double else { return nil }
            return SensorReading(name: name, celsius: celsius)
        }
    }
}
