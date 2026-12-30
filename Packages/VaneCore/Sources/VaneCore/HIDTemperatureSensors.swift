import CSensors
import Foundation

package struct SensorReading: Equatable, Sendable {
    package let name: String
    package let celsius: Double
}

package final class HIDTemperatureSensors {
    private let client: CFTypeRef

    package init?() {
        guard let client = vane_hid_open() else { return nil }
        self.client = client
    }

    package func read() -> [SensorReading] {
        let entries = vane_hid_copy_temperatures(client) as? [[String: Any]] ?? []
        return entries.compactMap { entry in
            guard let name = entry["name"] as? String, let celsius = entry["value"] as? Double else { return nil }
            return SensorReading(name: name, celsius: celsius)
        }
    }
}
