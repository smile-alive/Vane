import CSensors
import Foundation

/// One temperature sensor reported by the IOHIDEventSystem.
public struct SensorReading: Equatable, Sendable {
    public let name: String
    public let celsius: Double

    public init(name: String, celsius: Double) {
        self.name = name
        self.celsius = celsius
    }
}

/// Apple Silicon die temperatures, named by function. Reading needs no privileges.
public final class HIDTemperatureSensors {
    private let client: CFTypeRef

    /// Nil when the system exposes no temperature sensors.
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
