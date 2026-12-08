import Testing

@testable import VaneCore

struct FanPolicyTests {
    private func target(_ mode: FanMode, cpu: Double?, gpu: Double? = nil) -> Double? {
        FanPolicy.target(for: mode, cpu: cpu, gpu: gpu, minimum: 1000, maximum: 3600)
    }

    @Test func automaticNeverTakesControl() {
        #expect(target(.automatic, cpu: 80) == nil)
    }

    @Test func fullRunsAtTheMaximum() {
        #expect(target(.full, cpu: 30) == 3600)
    }

    @Test func handsBackAtTheSafetyLimitOfTheHotterDie() {
        #expect(target(.full, cpu: 95) == nil)
        #expect(target(.full, cpu: 50, gpu: 96) == nil)
    }

    @Test func handsBackWithoutTemperatures() {
        #expect(target(.full, cpu: nil) == nil)
    }

    private func custom(_ rpm: Double?, cpu: Double? = 50, gpu: Double? = nil) -> Double? {
        FanPolicy.target(for: .custom, customRPM: rpm, cpu: cpu, gpu: gpu, minimum: 1000, maximum: 3600)
    }

    @Test func customRunsTheTypedSpeedWithinFanLimits() {
        #expect(custom(2000) == 2000)
        #expect(custom(500) == 1000)
        #expect(custom(9000) == 3600)
    }

    @Test func safetyLimitHoldsUntilTheResumeTemperature() {
        #expect(!FanPolicy.isOverheated(94.9, wasOverheated: false))
        #expect(FanPolicy.isOverheated(95, wasOverheated: false))
        #expect(FanPolicy.isOverheated(92, wasOverheated: true))
        #expect(!FanPolicy.isOverheated(89.9, wasOverheated: true))
        #expect(FanPolicy.isOverheated(nil, wasOverheated: false))
    }

    private func fan(_ id: Int, _ minimum: Double?, _ maximum: Double?) -> Fan {
        Fan(id: id, rpm: 1200, minimumRPM: minimum, maximumRPM: maximum, isSystemControlled: true)
    }

    @Test func commonRangeIsWhatEveryFanSupports() {
        #expect(FanPolicy.commonSpeedRange(of: [fan(0, 1000, 3625), fan(1, 1200, 3400)]) == 1200...3400)
        #expect(FanPolicy.commonSpeedRange(of: []) == nil)
        #expect(FanPolicy.commonSpeedRange(of: [fan(0, 1000, 3625), fan(1, nil, 3400)]) == nil)
        #expect(FanPolicy.commonSpeedRange(of: [fan(0, 1000, 2000), fan(1, 2500, 3400)]) == nil)
    }

    @Test func customShareMapsOntoTheRange() {
        #expect(FanPolicy.customRPM(share: 0, in: 1000...3000) == 1000)
        #expect(FanPolicy.customRPM(share: 0.4, in: 1000...3000) == 1800)
        #expect(FanPolicy.customRPM(share: 1.5, in: 1000...3000) == 3000)
    }

    @Test func fanWithoutLimitsHasNoRange() {
        #expect(fan(0, nil, 3625).limits == nil)
        #expect(fan(0, 0, 3625).limits == nil)
        #expect(fan(0, 3625, 1000).limits == nil)
        #expect(fan(0, nil, nil).fraction == 0)
    }

    @Test func customKeepsTheSafetyRules() {
        #expect(custom(2000, cpu: 50, gpu: 95) == nil)
        #expect(custom(2000, cpu: nil) == nil)
        #expect(custom(nil) == nil)
        #expect(custom(.nan) == nil)
    }
}
