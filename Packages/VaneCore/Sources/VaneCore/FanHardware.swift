public protocol FanHardware {
    func snapshot() -> ThermalSnapshot
    /// 交还风扇时以固件上报的总数为准，快照可能不完整。
    func fanCount() throws(FanControlError) -> Int
    func hold(fan: Int, rpm: Double) throws(FanControlError)
    func restoreAutomatic(fan: Int) throws(FanControlError)
}

public final class SMCFanHardware: FanHardware {
    private let smc: SMC
    private let reader: ThermalReader
    private let writer: FanWriter

    public init() throws(SMCError) {
        smc = try SMC()
        reader = try ThermalReader(readsAuxiliary: false)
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
