/// 为 `FanController` 抽象硬件访问接口，便于测试替换 SMC 桩实现。
public protocol FanHardware {
    func snapshot() -> ThermalSnapshot
    /// 返回固件上报的风扇总数，包含转速无法读取的风扇。
    func fanCount() throws(FanControlError) -> Int
    func hold(fan: Int, rpm: Double) throws(FanControlError)
    func restoreAutomatic(fan: Int) throws(FanControlError)
}

/// 通过 AppleSMC 读写实际风扇与传感器。写入操作需要 root 权限。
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
