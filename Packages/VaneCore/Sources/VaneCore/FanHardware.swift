/// What `FanController` needs from the machine, so tests can run it against a fake instead of the SMC.
public protocol FanHardware {
    func snapshot() -> ThermalSnapshot
    /// Every fan the firmware reports, including fans whose speed can't be read.
    func fanCount() throws(FanControlError) -> Int
    func hold(fan: Int, rpm: Double) throws(FanControlError)
    func restoreAutomatic(fan: Int) throws(FanControlError)
}

/// The real fans and sensors, through AppleSMC. Needs root to write.
public final class SMCFanHardware: FanHardware {
    private let smc: SMC
    private let reader: ThermalReader
    private let writer: FanWriter

    public init() throws(SMCError) {
        smc = try SMC()
        reader = try ThermalReader()
        writer = FanWriter(smc: smc)
    }

    public func snapshot() -> ThermalSnapshot {
        reader.snapshot()
    }

    public func fanCount() throws(FanControlError) -> Int {
        guard let count = smc.number("FNum") else { throw .noFanCount }
        return Int(count)
    }

    public func hold(fan: Int, rpm: Double) throws(FanControlError) {
        try writer.hold(fan: fan, rpm: rpm)
    }

    public func restoreAutomatic(fan: Int) throws(FanControlError) {
        try writer.restoreAutomatic(fan: fan)
    }
}
