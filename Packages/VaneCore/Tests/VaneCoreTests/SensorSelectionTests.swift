import Testing

@testable import VaneCore

struct SensorSelectionTests {
    @Test func averagesLiveCPUSensorsAndSkipsPlaceholders() {
        // Shape of an idle M4 Max: gated P-cores at 40.0 or single digits, E-cores live.
        let readings: [String: Double] = [
            "Tp01": 4.0, "Tp0A": 40.0, "Tp1i": 37.0, "Te05": 35.0, "Tg0K": 31.6, "Ta01": 9.4,
        ]
        #expect(SensorSelection.average(of: readings, prefixes: SensorSelection.cpuPrefixes) == 36)
        #expect(SensorSelection.average(of: readings, prefixes: SensorSelection.gpuPrefixes) == 31.6)
    }

    @Test func returnsNilWithoutLiveSensors() {
        #expect(SensorSelection.average(of: ["Tp01": 2.5, "Tp0A": 40.0], prefixes: ["Tp"]) == nil)
        #expect(SensorSelection.average(of: [:], prefixes: ["Tg"]) == nil)
    }

    @Test func systemChipUsesPMUDieSensorsOnly() {
        let readings = [
            SensorReading(name: "PMU tdie1", celsius: 31),
            SensorReading(name: "PMU tdie2", celsius: 33),
            SensorReading(name: "PMU tcal", celsius: 51.9),
            SensorReading(name: "NAND CH0 temp", celsius: 25),
        ]
        #expect(SensorSelection.systemChip(from: readings) == 32)
        #expect(SensorSelection.systemChip(from: []) == nil)
    }

    @Test func fanFractionIsClamped() {
        #expect(Fan(id: 0, rpm: 989, minimumRPM: 1000, maximumRPM: 3625, isSystemControlled: true).fraction > 0.27)
        #expect(Fan(id: 0, rpm: 4000, minimumRPM: 1000, maximumRPM: 3625, isSystemControlled: true).fraction == 1)
        #expect(Fan(id: 0, rpm: 500, minimumRPM: 0, maximumRPM: 0, isSystemControlled: true).fraction == 0)
    }
}
