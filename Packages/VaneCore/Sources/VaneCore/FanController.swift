import Foundation
import os

/// Runs a fan mode in the privileged helper: re-evaluates targets every 2 s and returns every fan to
/// firmware control when the mode ends. A failed handback is retried until it succeeds, because a fan
/// left in manual mode has no other way back short of a restart.
public actor FanController {
    /// Identifies the client that set the mode. A counter rather than an object address, which the
    /// system can reuse for a later connection.
    public typealias Owner = UInt64

    /// Ticks in a row that may fail before the mode is given up and the fans handed back.
    static let failureLimit = 3

    /// How long shutdown keeps retrying a failed handback. Must stay under the ExitTimeOut in the helper's
    /// launchd plist, or launchd kills the helper mid-retry.
    static let shutdownRetryLimit: Duration = .seconds(25)

    private let hardware: any FanHardware
    private let tickInterval: Duration
    private let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "fan-control")
    /// Told which client lost its mode when ticks keep failing, so the helper can drop that client.
    private let onAbandon: @Sendable (Owner) -> Void

    private var mode = FanMode.automatic
    private var customRPM: Double?
    private var owner: Owner?
    private var loop: Task<Void, Never>?
    /// Fans this controller has taken out of firmware control and not yet handed back.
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

    /// A previous helper may have crashed while holding fans: start from firmware control, and keep retrying
    /// in the background if that fails.
    public func startFromFirmwareControl() {
        do {
            try handBack()
        } catch {
            log.error("handback at startup failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Applies `mode` on behalf of `owner`. `customRPM` drives `.custom`. Throws when the fans could not be
    /// set; for `.automatic` that means the handback failed and keeps being retried in the background.
    public func apply(_ mode: FanMode, customRPM: Double? = nil, owner: Owner) throws(FanControlError) {
        // A command queued before SIGTERM must not take the fans back between shutdown() and exit.
        guard !isShutDown else { throw .shuttingDown }
        // Another client takes over: drop the previous one, so its panel stops showing a mode it lost.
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
            // The first tick runs inline so a rejected write reaches the app as an error.
            try tick()
        } catch {
            endMode()
            try? handBack()
            throw error
        }
        startLoop()
    }

    /// The client that set the mode went away (quit, crash, lost connection).
    public func connectionClosed(_ connection: Owner) {
        guard connection == owner else { return }
        do {
            try apply(.automatic, owner: connection)
        } catch {
            log.error("handback after disconnect failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// SIGTERM: stop driving the fans first, so no tick writes manual mode after the handback. A fan left in
    /// manual mode stays there until a restart once the helper is gone, so a failed handback is retried for
    /// as long as launchd lets the helper live.
    public func shutdown() async {
        isShutDown = true
        stopLoop()
        endMode()
        let deadline = ContinuousClock.now + Self.shutdownRetryLimit
        while true {
            do {
                try restoreAll()
                held = []
                return
            } catch {
                log.error("handback at shutdown failed: \(String(describing: error), privacy: .public)")
                guard ContinuousClock.now < deadline else { return }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Hands every fan the firmware reports back to its own control, held or not. Tries every fan before
    /// throwing the first failure.
    private func restoreAll() throws(FanControlError) {
        var firstError: FanControlError?
        for fan in 0..<(try hardware.fanCount()) {
            do {
                try hardware.restoreAutomatic(fan: fan)
            } catch {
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

    /// Hands every fan back. On failure keeps retrying every 2 s until it succeeds or a new mode starts.
    private func handBack() throws(FanControlError) {
        do {
            try restoreAll()
            held = []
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

    /// Internal so tests can run ticks without waiting for the loop.
    func loopTick() {
        // The loop may have been cancelled while it waited to enter the actor.
        guard !Task.isCancelled else { return }
        guard mode != .automatic else {
            // Only a failed handback keeps the loop running without a mode.
            do {
                try restoreAll()
                held = []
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

    /// Ticks keep failing: give up the mode, hand the fans back and tell the helper which client lost it.
    private func abandon() {
        log.error("giving up \(self.mode.rawValue, privacy: .public) after \(Self.failureLimit) failed ticks")
        let owner = self.owner
        stopLoop()
        endMode()
        try? handBack()
        if let owner { onAbandon(owner) }
    }

    /// Sets every fan for the current mode. Each fan is handled on its own, so one failing fan never keeps
    /// the others from being handed back; the first failure is thrown after all of them were tried.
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
            // Typed so the rethrow of a failed hold stays a FanControlError.
            do throws(FanControlError) {
                if let target {
                    do {
                        try hardware.hold(fan: fan.id, rpm: target)
                    } catch {
                        // An SMC error can come after the mode write already took the fan out of firmware
                        // control. The other errors are thrown before any write, and marking those fans held
                        // would make every handback retry a fan that can't be written.
                        if case .smc = error { held.insert(fan.id) }
                        throw error
                    }
                    held.insert(fan.id)
                } else if held.contains(fan.id) || !fan.isSystemControlled {
                    try hardware.restoreAutomatic(fan: fan.id)
                    held.remove(fan.id)
                }
            } catch {
                firstError = firstError ?? error
            }
        }
        // A held fan that dropped out of the snapshot (its speed key failed to read) still goes back.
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
