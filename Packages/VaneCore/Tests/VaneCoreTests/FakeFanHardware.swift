import Synchronization

@testable import VaneCore

/// Fans that live in memory: records every write and fails the ones a test asks it to.
final class FakeFanHardware: FanHardware, Sendable {
    struct State {
        var fans: [Fan]
        var cpuPeak: Double? = 50
        var gpuPeak: Double? = 50
        /// Fans in manual mode, with their target.
        var manual: [Int: Double] = [:]
        /// Fans whose target write fails after the mode write succeeded.
        var failTargetWrite: Set<Int> = []
        /// Fans whose limits can't be read, so hold fails before any write.
        var noLimits: Set<Int> = []
        var failRestore: Set<Int> = []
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
            let fans = state.fans.map { fan in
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
