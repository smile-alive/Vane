import Testing

@testable import VaneCore

struct SensorSelectionTests {
    @Test func averagesLiveCPUSensorsAndSkipsPlaceholders() {
        let readings: [String: Double] = [
            "Tp01": 4.0, "Tp0A": 40.0, "Tp1i": 37.0, "Te05": 35.0, "Tg0K": 31.6, "Ta01": 9.4,
        ]
        #expect(SensorSelection.average(of: readings, prefixes: SensorSelection.cpuPrefixes) == 36)
        #expect(SensorSelection.average(of: readings, prefixes: SensorSelection.gpuPrefixes) == 31.6)
    }

    @Test func peakFindsTheHottestCoreAmongManyCoolOnes() {
        var readings = Dictionary(uniqueKeysWithValues: (0..<20).map { ("Tp\($0)", 45.0) })
        readings["Tp1x"] = 97
        readings["Tp0A"] = 40
        #expect(SensorSelection.peak(of: readings, prefixes: SensorSelection.cpuPrefixes) == 97)
        let average = SensorSelection.average(of: readings, prefixes: SensorSelection.cpuPrefixes) ?? 0
        #expect(average < 50)
        let peak = SensorSelection.peak(of: readings, prefixes: SensorSelection.cpuPrefixes)
        #expect(FanPolicy.target(for: .full, cpu: peak, gpu: nil, minimum: 1000, maximum: 3600) == nil)
    }

    @Test func implausiblyHotReadingCountsForThePeakOnly() {
        let readings = ["Tp01": 45.0, "Tp02": 128.0]
        #expect(SensorSelection.peak(of: readings, prefixes: SensorSelection.cpuPrefixes) == 128)
        #expect(SensorSelection.average(of: readings, prefixes: SensorSelection.cpuPrefixes) == 45)
    }

    // 读数取自一台空闲的 M3 Max：https://github.com/exelban/stats/files/13626994/smc.txt
    // Tf06 这类键在空闲时仍停在 90 °C 左右，计入后会一直按过热处理。
    @Test func anIdleM3MaxIsNotOverheated() {
        let readings: [String: Double] = [
            "Tp0z": 41.4, "Tp1R": 37.0, "Te06": 36.9, "Tf04": 27.5, "Tf06": 91.9, "Tf46": 87.7,
        ]
        let cpu = SensorSelection.peak(of: readings, prefixes: SensorSelection.cpuPrefixes)
        let gpu = SensorSelection.peak(of: readings, prefixes: SensorSelection.gpuPrefixes)
        #expect(FanPolicy.hottest(cpu: cpu, gpu: gpu) == 41.4)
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
