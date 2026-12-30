import Foundation
import os

/// helper 意外退出后，风扇可能保持手动模式直到系统重启。
public actor FanController {
    /// 连接编号必须唯一，系统可能复用旧连接的内存地址。
    public typealias Owner = UInt64

    static let failureLimit = 3

    // 重试时限必须短于 launchd 的 ExitTimeOut。
    static let shutdownRetryLimit: Duration = .seconds(25)

    private let hardware: any FanHardware
    private let tickInterval: Duration
    private let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "fan-control")
    private let onAbandon: @Sendable (Owner) -> Void

    private var mode = FanMode.automatic
    private var customRPM: Double?
    private var owner: Owner?
    private var loop: Task<Void, Never>?
    private var held: Set<Int> = []
    private var overheated = false
    private var failures = 0
    private var isShutDown = false

    init(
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

    public func startFromFirmwareControl() {
        do {
            try handBack()
        } catch {
            log.error("handback at startup failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// 切换到 `.automatic` 失败后，控制器仍会在后台重试交还。
    public func apply(_ mode: FanMode, customRPM: Double? = nil, owner: Owner) throws(FanControlError) {
        // 收到 SIGTERM 前排队的命令可能在交还风扇后才执行。
        guard !isShutDown else { throw .shuttingDown }
        // 被接管的 App 只看到连接中断，会当成 helper 崩溃再发一次自动，不能让它踢掉新的控制者。
        if mode == .automatic, let current = self.owner, current != owner { return }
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
            try tick()
        } catch {
            endMode()
            try? handBack()
            throw error
        }
        startLoop()
    }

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

    func loopTick() {
        // 等待进入 actor 时，旧循环可能已取消。
        guard !Task.isCancelled else { return }
        guard mode != .automatic else {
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

    private func abandon() {
        log.error("giving up \(self.mode.rawValue, privacy: .public) after \(Self.failureLimit) failed ticks")
        let owner = self.owner
        stopLoop()
        endMode()
        try? handBack()
        if let owner { onAbandon(owner) }
    }

    // 一个风扇写入失败时，仍须尝试交还其他风扇。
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
            do throws(FanControlError) {
                if let target {
                    do {
                        try hardware.hold(fan: fan.id, rpm: target)
                    } catch {
                        // 只有 SMC 错误可能发生在切到手动模式后，例如目标转速写入失败。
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
        // 读不到 FNum 时快照为空，仍需交还记录在 held 中的风扇。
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
