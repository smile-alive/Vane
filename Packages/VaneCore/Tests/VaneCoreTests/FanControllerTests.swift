import Synchronization
import Testing

@testable import VaneCore

/// 控制器按顺序放弃的 owner。
private final class Abandoned: Sendable {
    private let owners = Mutex<[FanController.Owner]>([])
    func append(_ owner: FanController.Owner) { owners.withLock { $0.append(owner) } }
    var all: [FanController.Owner] { owners.withLock { $0 } }
}

struct FanControllerTests {
    private let abandoned = Abandoned()
    private let fans = FakeFanHardware()

    /// 后台循环每小时运行一次，测试需调用 `loopTick()` 才会执行 tick。
    private func controller() -> FanController {
        FanController(hardware: fans, tickInterval: .seconds(3600)) { [abandoned] owner in
            abandoned.append(owner)
        }
    }

    @Test func fullHoldsEveryFanAtItsMaximum() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        #expect(fans.manual == [0: 3600, 1: 3600])
    }

    @Test func automaticHandsEveryFanBack() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        try await controller.apply(.automatic, owner: 1)
        #expect(fans.manual.isEmpty)
    }

    @Test func overheatingHandsBackUntilBelowTheResumeTemperature() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        fans.state.withLock { $0.cpuPeak = FanPolicy.safetyLimit }
        await controller.loopTick()
        #expect(fans.manual.isEmpty)
        // 温度介于两个阈值之间时，固件继续控制风扇。
        fans.state.withLock { $0.cpuPeak = FanPolicy.resumeTemperature + 1 }
        await controller.loopTick()
        #expect(fans.manual.isEmpty)
        fans.state.withLock { $0.cpuPeak = FanPolicy.resumeTemperature - 1 }
        await controller.loopTick()
        #expect(fans.manual == [0: 3600, 1: 3600])
    }

    @Test func aFanWhoseTargetWriteFailedIsStillHandedBack() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        // 过热后控制器交还全部风扇，当前不再控制风扇。
        fans.state.withLock { $0.cpuPeak = FanPolicy.safetyLimit }
        await controller.loopTick()
        // 控制器重新接管时，风扇 1 的模式写入成功，目标转速写入失败。此时风扇 1 仍处于手动模式。
        fans.state.withLock { state in
            state.cpuPeak = 50
            state.failTargetWrite = [1]
        }
        await controller.loopTick()
        #expect(fans.manual.keys.sorted() == [0, 1])
        // 随后 Mac 过热，快照中不再包含风扇 1。
        fans.state.withLock { state in
            state.failTargetWrite = []
            state.fans.removeAll { $0.id == 1 }
            state.cpuPeak = FanPolicy.safetyLimit
        }
        await controller.loopTick()
        #expect(fans.manual.isEmpty)
    }

    @Test func aFanThatCantBeWrittenIsNotRetriedForever() async throws {
        fans.state.withLock { $0.noLimits = [1] }
        let controller = controller()
        await #expect(throws: FanControlError.noLimits(fan: 1)) {
            try await controller.apply(.full, owner: 1)
        }
        #expect(fans.manual.isEmpty)
    }

    @Test func aRejectedFirstTickThrowsAndHandsBack() async throws {
        fans.state.withLock { $0.failTargetWrite = [0] }
        let controller = controller()
        await #expect(throws: FanControlError.self) {
            try await controller.apply(.full, owner: 1)
        }
        #expect(fans.manual.isEmpty)
    }

    @Test func threeFailedTicksAbandonTheMode() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 7)
        fans.state.withLock { $0.failTargetWrite = [0] }
        for _ in 1..<FanController.failureLimit {
            await controller.loopTick()
        }
        #expect(abandoned.all.isEmpty)
        await controller.loopTick()
        #expect(abandoned.all == [7])
        #expect(fans.manual.isEmpty)
    }

    @Test func aFailedHandbackIsRetried() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        fans.state.withLock { $0.failRestore = [0] }
        await #expect(throws: FanControlError.self) {
            try await controller.apply(.automatic, owner: 1)
        }
        #expect(fans.manual.keys.sorted() == [0])
        fans.state.withLock { $0.failRestore = [] }
        await controller.loopTick()
        #expect(fans.manual.isEmpty)
    }

    @Test func onlyTheOwnersDisconnectHandsBack() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        await controller.connectionClosed(2)
        #expect(fans.manual.count == 2)
        await controller.connectionClosed(1)
        #expect(fans.manual.isEmpty)
    }

    @Test func aNewClientTakingOverDropsThePreviousOne() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        try await controller.apply(.custom, customRPM: 2000, owner: 2)
        #expect(abandoned.all == [1])
        #expect(fans.manual == [0: 2000, 1: 2000])
    }

    @Test func shutdownHandsBackAndRefusesLaterModes() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        await controller.shutdown()
        #expect(fans.manual.isEmpty)
        await #expect(throws: FanControlError.shuttingDown) {
            try await controller.apply(.full, owner: 1)
        }
        #expect(fans.manual.isEmpty)
    }

    @Test func aNewModeFinishesAHandbackThatFailedAtStartup() async throws {
        fans.state.withLock {
            $0.manual = [1: 1400]
            $0.failRestore = [1]
        }
        let controller = controller()
        await controller.startFromFirmwareControl()
        fans.state.withLock {
            $0.failRestore = []
            $0.hidden = [1]
        }
        try await controller.apply(.full, owner: 1)
        #expect(fans.manual == [0: 3600])
    }

    @Test func shutdownStartsNoRoundThatCannotFinishBeforeTheDeadline() async throws {
        let controller = controller()
        try await controller.apply(.full, owner: 1)
        fans.state.withLock { $0.failRestore = [0] }
        let started = ContinuousClock.now
        await controller.shutdown(receivedAt: .now - FanController.shutdownRetryLimit + .seconds(1))
        #expect(ContinuousClock.now - started < FanController.shutdownRetryPause)
        #expect(fans.manual.keys.sorted() == [0])
    }

    @Test func startupHandsBackFansAPreviousHelperLeftInManualMode() async throws {
        fans.state.withLock { $0.manual = [0: 3600] }
        await controller().startFromFirmwareControl()
        #expect(fans.manual.isEmpty)
    }
}
