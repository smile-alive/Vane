import Synchronization

@testable import VaneCore

/// 内存中的模拟风扇硬件。记录每次写入，并按测试配置让指定写入失败。
final class FakeFanHardware: FanHardware, Sendable {
    struct State {
        var fans: [Fan]
        var cpuPeak: Double? = 50
        var gpuPeak: Double? = 50
        /// 处于手动模式的风扇及其目标 RPM。
        var manual: [Int: Double] = [:]
        /// 模式写入成功但目标转速写入失败的风扇。
        var failTargetWrite: Set<Int> = []
        /// 无法读取转速上下限的风扇，`hold` 会在写入前失败。
        var noLimits: Set<Int> = []
        var failRestore: Set<Int> = []
        // 只从快照中隐藏风扇，保留固件上报的总数。
        var hidden: Set<Int> = []
    }

    let state: Mutex<State>

    init(fanCount: Int = 2) {
        state = Mutex(
            State(
                fans: (0..<fanCount).map {
                    Fan(id: $0, rpm: 1000, minimumRPM: 1000, maximumRPM: 3600, isSystemControlled: true)
                }))
    }

    func snapshot() -> ThermalSnapshot {
        state.withLock { state in
            let fans = state.fans.filter { !state.hidden.contains($0.id) }.map { fan in
                Fan(
                    id: fan.id, rpm: fan.rpm, minimumRPM: fan.minimumRPM, maximumRPM: fan.maximumRPM,
                    isSystemControlled: state.manual[fan.id] == nil)
            }
            return ThermalSnapshot(fans: fans, cpuPeak: state.cpuPeak, gpuPeak: state.gpuPeak)
        }
    }

    func fanCount() throws(FanControlError) -> Int {
        state.withLock { $0.fans.count }
    }

    func hold(fan: Int, rpm: Double) throws(FanControlError) {
        try state.withLock { state throws(FanControlError) in
            if state.noLimits.contains(fan) { throw .noLimits(fan: fan) }
            state.manual[fan] = state.manual[fan] ?? 0
            if state.failTargetWrite.contains(fan) { throw .smc(.writeFailed("F\(fan)Tg", 0)) }
            state.manual[fan] = rpm
        }
    }

    func restoreAutomatic(fan: Int) throws(FanControlError) {
        try state.withLock { state throws(FanControlError) in
            if state.failRestore.contains(fan) { throw .smc(.writeFailed("F\(fan)md", 0)) }
            state.manual[fan] = nil
        }
    }

    var manual: [Int: Double] { state.withLock { $0.manual } }
}
