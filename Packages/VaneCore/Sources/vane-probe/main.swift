// 输出当前 Mac 的 SMC 风扇与温度 key，用于验证新芯片的传感器映射。
// 在 Packages/VaneCore 下运行 `swift run vane-probe`，或运行 `sudo vane-probe test-write` 测试风扇写入路径。
import Foundation
import VaneCore

if CommandLine.arguments.dropFirst().first == "test-write" {
    exit(runWriteTest())
}

let smc: SMC
do {
    smc = try SMC()
} catch {
    print("FAIL: cannot open AppleSMC: \(error)")
    exit(1)
}

let keys = smc.allKeys()
print("keys: \(keys.count)")

print("\n# fans")
for key in keys where key.hasPrefix("F") {
    guard let value = try? smc.read(key) else { continue }
    print("\(key) [\(value.type)] \(value.number.map { String($0) } ?? value.bytes.description)")
}

print("\n# HID temperature sensors")
for reading in HIDTemperatureSensors()?.read().sorted(by: { $0.name < $1.name }) ?? [] {
    print("\(reading.name): \(String(format: "%.1f", reading.celsius))")
}

print("\n# SMC temperatures (flt, 0..150 °C)")
for key in keys where key.hasPrefix("T") {
    guard let value = try? smc.read(key), value.type == "flt ", let number = value.number, number > 0, number < 150
    else { continue }
    print("\(key) \(String(format: "%.1f", number))")
}

print("\n# panel values")
let snapshot = try ThermalReader().snapshot()
for fan in snapshot.fans {
    let range = fan.limits.map { "\(Int($0.lowerBound))-\(Int($0.upperBound))" } ?? "limits unreadable"
    let rpm = fan.rpm.map { String(Int($0)) } ?? "?"
    let system = fan.isSystemControlled.map(String.init) ?? "?"
    print("fan \(fan.id): \(rpm) rpm (\(range)) system=\(system)")
}
print("cpu: \(snapshot.cpu.map { String(format: "%.1f", $0) } ?? "--")")
print("gpu: \(snapshot.gpu.map { String(format: "%.1f", $0) } ?? "--")")
print("auxiliary: \(snapshot.auxiliary.map { "\($0)" } ?? "--")")
