import Testing

@testable import VaneCore

struct FanPolicyTests {
    private func target(_ mode: FanMode, cpu: Double?, gpu: Double? = nil) -> Double? {
        FanPolicy.target(for: mode, cpu: cpu, gpu: gpu, minimum: 1000, maximum: 3600)
    }

    @Test func automaticNeverTakesControl() {
        #expect(target(.automatic, cpu: 80) == nil)
    }

    @Test func curvesFollowTheHotterDie() {
        #expect(target(.quiet, cpu: 50) == 1000)
        #expect(target(.quiet, cpu: 77.5) == 2300)
        #expect(target(.performance, cpu: 40) == 1000)
        #expect(target(.performance, cpu: 75) == 3600)
        #expect(target(.performance, cpu: 45, gpu: 57.5) == 2300)
        #expect(target(.full, cpu: 30) == 3600)
    }

    @Test func handsBackAtTheSafetyLimit() {
        #expect(target(.full, cpu: 95) == nil)
        #expect(target(.quiet, cpu: 50, gpu: 96) == nil)
    }

    @Test func handsBackWithoutTemperatures() {
        #expect(target(.full, cpu: nil) == nil)
    }
}
