import Foundation
import os

/// 在特权 helper 中执行风扇模式。每 2 秒重新计算目标转速，模式结束时将所有风扇交还固件控制。
/// 若交还失败则持续重试直至成功，因为停留在手动模式的风扇在重启前不会恢复自动控制。
public actor FanController {
    /// 标识设置当前模式的客户端。使用单调递增计数器而非对象地址，避免系统复用后续连接的地址。
    public typealias Owner = UInt64

    /// 连续 tick 失败达到此次数后，结束当前模式并将风扇交还固件。
    static let failureLimit = 3

    /// 退出时重试交还失败的最长时长。必须小于 helper launchd plist 中的 `ExitTimeOut`，
    /// 否则 launchd 会在重试中途强制终止 helper。
    static let shutdownRetryLimit: Duration = .seconds(25)

    private let hardware: any FanHardware
    private let tickInterval: Duration
    private let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "fan-control")
    /// 通知 helper 哪个客户端失去了控制权，以便断开该连接。
    private let onAbandon: @Sendable (Owner) -> Void

    private var mode = FanMode.automatic
    private var customRPM: Double?
    private var owner: Owner?
    private var loop: Task<Void, Never>?
    /// 已脱离固件控制且尚未交还的风扇编号集合。
    private var held: Set<Int> = []
    private var overheated = false
    private var failures = 0
    private var isShutDown = false

    public init(
        hardware: sending any FanHardware, tickInterval: Duration = .seconds(2),
        onAbandon: @escaping @Sendable (Owner) -> Void
    ) {
        self.hardware = hardware
        self.tickInterval = tickInterval
        self.onAbandon = onAbandon
    }

    public init(onAbandon: @escaping @Sendable (Owner) -> Void) throws(SMCError) {
        self.init(hardware: try SMCFanHardware(), onAbandon: onAbandon)
    }

    /// 启动时恢复固件控制，防止上一个 helper 崩溃后遗留手动接管的风扇。
    /// 若交还失败则在后台持续重试。
    public func startFromFirmwareControl() {
        do {
            try handBack()
        } catch {
            log.error("handback at startup failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// 代表 `owner` 应用 `mode`，`.custom` 模式下使用 `customRPM`。设置风扇失败时抛出错误。
    /// 对于 `.automatic`，抛出错误表示交还失败，控制器会在后台继续重试。
    public func apply(_ mode: FanMode, customRPM: Double? = nil, owner: Owner) throws(FanControlError) {
        // 防止 SIGTERM 前入队的指令在 shutdown() 与进程退出之间重新接管风扇。
        guard !isShutDown else { throw .shuttingDown }
        // 其他客户端接管时断开原客户端，避免其面板继续显示已失效的模式。
        if let previous = self.owner, previous != owner { onAbandon(previous) }
        stopLoop()
        guard mode != .automatic else {
            endMode()
            try handBack()
            return
        }
        self.mode = mode
        self.customRPM = customRPM
        self.owner = owner
        failures = 0
        do {
            // 首次 tick 同步执行，写入失败时直接把错误返回给 app。
            try tick()
        } catch {
            endMode()
            try? handBack()
            throw error
        }
        startLoop()
    }

    /// 设置模式的客户端断开、退出或崩溃时，恢复自动控制。
    public func connectionClosed(_ connection: Owner) {
        guard connection == owner else { return }
        do {
            try apply(.automatic, owner: connection)
        } catch {
            log.error("handback after disconnect failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// `receivedAt` 是 helper 收到 SIGTERM 的时刻。
    public func shutdown(receivedAt: ContinuousClock.Instant = .now) async {
        isShutDown = true
        stopLoop()
        endMode()
        let deadline = receivedAt + Self.shutdownRetryLimit
        while true {
            do {
                try restoreAll()
                return
            } catch {
                log.error("handback at shutdown failed: \(String(describing: error), privacy: .public)")
                // 风扇逐个交还，剩余时间要够完成整轮重试。
                let round = FanWriter.modeWriteRetry * ((try? hardware.fanCount()) ?? 1)
                guard ContinuousClock.now + Self.shutdownRetryPause + round <= deadline else { return }
                try? await Task.sleep(for: Self.shutdownRetryPause)
            }
        }
    }

    static let shutdownRetryPause: Duration = .seconds(1)

    // 切换模式会停止重试循环。SMC 写入失败时，用 held 记录仍需交还的风扇。
    private func restoreAll() throws(FanControlError) {
        var firstError: FanControlError?
        for fan in 0..<(try hardware.fanCount()) {
            do {
                try hardware.restoreAutomatic(fan: fan)
                held.remove(fan)
            } catch {
                if case .smc = error { held.insert(fan) }
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }

    private func endMode() {
        mode = .automatic
        customRPM = nil
        owner = nil
    }

    /// 将所有风扇交还固件控制。失败时每 2 秒重试一次，直到成功或启动新模式。
    private func handBack() throws(FanControlError) {
        do {
            try restoreAll()
        } catch {
            log.error("handback failed, retrying: \(String(describing: error), privacy: .public)")
            startLoop()
            throw error
        }
    }

    private func startLoop() {
        loop = Task { [weak self, tickInterval] in
            while true {
                do {
                    try await Task.sleep(for: tickInterval)
                } catch {
                    return
                }
                await self?.loopTick()
            }
        }
    }

    private func stopLoop() {
        loop?.cancel()
        loop = nil
    }

    /// 执行单次控制 tick。保持 internal 可见性，便于测试直接驱动而不必等待循环。
    func loopTick() {
        // 等待进入 actor 期间，调用方可能已取消该循环。
        guard !Task.isCancelled else { return }
        guard mode != .automatic else {
            // 仅在交还失败时，循环才会在无模式状态下继续运行。
            do {
                try restoreAll()
                stopLoop()
                log.notice("handback succeeded on retry")
            } catch {
                log.error("handback retry failed: \(String(describing: error), privacy: .public)")
            }
            return
        }
        do {
            try tick()
            failures = 0
        } catch {
            failures += 1
            log.error("tick failed (\(self.failures)): \(String(describing: error), privacy: .public)")
            if failures >= Self.failureLimit { abandon() }
        }
    }

    /// 连续 tick 失败后放弃当前模式，交还风扇并通知 helper 哪个客户端失去了控制权。
    private func abandon() {
        log.error("giving up \(self.mode.rawValue, privacy: .public) after \(Self.failureLimit) failed ticks")
        let owner = self.owner
        stopLoop()
        endMode()
        try? handBack()
        if let owner { onAbandon(owner) }
    }

    /// 按当前模式设置每个风扇。各风扇独立处理，防止单个风扇出错阻塞其余风扇交还，全部尝试后再抛出首个错误。
    private func tick() throws(FanControlError) {
        let snapshot = hardware.snapshot()
        overheated = FanPolicy.isOverheated(
            FanPolicy.hottest(cpu: snapshot.cpuPeak, gpu: snapshot.gpuPeak), wasOverheated: overheated)
        var firstError: FanControlError?
        for fan in snapshot.fans {
            let target =
                overheated
                ? nil
                : fan.limits.flatMap { limits in
                    FanPolicy.target(
                        for: mode, customRPM: customRPM, cpu: snapshot.cpuPeak, gpu: snapshot.gpuPeak,
                        minimum: limits.lowerBound, maximum: limits.upperBound)
                }
            // 显式指定错误类型，让重新抛出的 hold 错误保持为 FanControlError。
            do throws(FanControlError) {
                if let target {
                    do {
                        try hardware.hold(fan: fan.id, rpm: target)
                    } catch {
                        // SMC 错误可能发生在模式写入已经令风扇脱离固件控制之后；
                        // 其余错误在写入前就会失败，若将其标为已接管，会导致每次交还都反复重试不可写的风扇。
                        if case .smc = error { held.insert(fan.id) }
                        throw error
                    }
                    held.insert(fan.id)
                } else if held.contains(fan.id) || fan.isSystemControlled == false {
                    try hardware.restoreAutomatic(fan: fan.id)
                    held.remove(fan.id)
                }
            } catch {
                firstError = firstError ?? error
            }
        }
        // 转速 key 读取失败的风扇不会出现在快照中，此处把已接管的这类风扇恢复自动控制。
        for id in held.subtracting(snapshot.fans.map(\.id)) {
            do {
                try hardware.restoreAutomatic(fan: id)
                held.remove(id)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }
}
