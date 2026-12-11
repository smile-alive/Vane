import CSensors
import Foundation

/// 表示来自 `IOHIDEventSystem` 的单条温度传感器读数。
public struct SensorReading: Equatable, Sendable {
    public let name: String
    public let celsius: Double

    public init(name: String, celsius: Double) {
        self.name = name
        self.celsius = celsius
    }
}

/// 读取按功能命名的 Apple Silicon 芯片温度。读取无需特权。
public final class HIDTemperatureSensors {
    private let client: CFTypeRef

    /// 系统未暴露温度传感器时返回 `nil`。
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
