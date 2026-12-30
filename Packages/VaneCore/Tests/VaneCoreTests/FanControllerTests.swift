import Synchronization
import Testing

@testable import VaneCore

private final class Abandoned: Sendable {
    private let owners = Mutex<[FanController.Owner]>([])
    func append(_ owner: FanController.Owner) { owners.withLock { $0.append(owner) } }
    var all: [FanController.Owner] { owners.withLock { $0 } }
}

struct FanControllerTests {
    private let abandoned = Abandoned()
    private let fans = FakeFanHardware()

    // 多数测试手动调用 loopTick()，默认的长间隔可避免后台轮询干扰断言。
    private func controller(tickInterval: Duration = .seconds(3600)) -> FanController {
        FanController(hardware: fans, tickInterval: tickInterval) { [abandoned] owner in
            abandoned.append(owner)
        }
    }

    private func wait(until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            try #require(ContinuousClock.now < deadline, "timed out waiting for the background loop")
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test func aFailedHandbackIsRetriedInTheBackground() async throws {
        let controller = controller(tickInterval: .milliseconds(10))
        try await controller.apply(.full, owner: 1)
        fans.state.withLock { $0.failRestore = [0] }
        await #expect(throws: FanControlError.self) {
            try await controller.apply(.automatic, owner: 1)
        }
        fans.state.withLock { $0.failRestore = [] }
        try await wait { fans.manual.isEmpty }
        // 循环只弱引用控制器，等待期间要让它活着。
        await controller.shutdown()
    }

    @Test func theLoopKeepsCheckingTemperaturesWhileAModeIsOn() async throws {
        let controller = controller(tickInterval: .milliseconds(10))
        try await controller.apply(.full, owner: 1)
        fans.state.withLock { $0.cpuPeak = FanPolicy.safetyLimit }
        try await wait { fans.manual.isEmpty }
        await controller.shutdown()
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
        fans.state.withLock { $0.cpuPeak = FanPolicy.safetyLimit }
        await controller.loopTick()
        fans.state.withLock { state in
            state.cpuPeak = 50
            state.failTargetWrite = [1]
        }
        await controller.loopTick()
        #expect(fans.manual.keys.sorted() == [0, 1])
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

    @Test func automaticFromAClientWithoutControlLeavesTheControllerAlone() async throws {
        let controller = controller(tickInterval: .milliseconds(10))
        try await controller.apply(.full, owner: 1)
        try await controller.apply(.custom, customRPM: 2000, owner: 2)
        try await controller.apply(.automatic, owner: 3)
        #expect(fans.manual == [0: 2000, 1: 2000])
        #expect(abandoned.all == [1])
        await controller.connectionClosed(3)
        #expect(fans.manual == [0: 2000, 1: 2000])
        // 后台循环也没有停。
        fans.state.withLock { $0.cpuPeak = FanPolicy.safetyLimit }
        try await wait { fans.manual.isEmpty }
        fans.state.withLock { $0.cpuPeak = 50 }
        try await wait { fans.manual == [0: 2000, 1: 2000] }
        try await controller.apply(.automatic, owner: 2)
        #expect(fans.manual.isEmpty)
    }

    @Test func anyClientsAutomaticHandsBackWhenNobodyHasControl() async throws {
        fans.state.withLock { $0.manual = [0: 3600] }
        try await controller().apply(.automatic, owner: 5)
        #expect(fans.manual.isEmpty)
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
