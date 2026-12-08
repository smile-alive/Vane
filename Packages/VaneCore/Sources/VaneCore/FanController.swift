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

    private let reader: ThermalReader
    private let writer: FanWriter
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

    public init(onAbandon: @escaping @Sendable (Owner) -> Void) throws(SMCError) {
        reader = try ThermalReader()
        writer = FanWriter(smc: try SMC())
        self.onAbandon = onAbandon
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

    /// SIGTERM: stop driving the fans first, so no tick writes manual mode after the handback.
    public func shutdown() {
        isShutDown = true
        stopLoop()
        endMode()
        do {
            try Self.restoreFirmwareControl()
        } catch {
            log.error("handback at shutdown failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Hands every fan the firmware reports back to its own control. Tries every fan before throwing the
    /// first failure. Outside the actor so the helper can run it at startup, before anything else.
    public nonisolated static func restoreFirmwareControl() throws(FanControlError) {
        let smc: SMC
        do {
            smc = try SMC()
        } catch {
            throw .smc(error)
        }
        guard let count = smc.number("FNum") else { throw .noFanCount }
        let writer = FanWriter(smc: smc)
        var firstError: FanControlError?
        for fan in 0..<Int(count) {
            do {
                try writer.restoreAutomatic(fan: fan)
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
            try Self.restoreFirmwareControl()
            held = []
        } catch {
            log.error("handback failed, retrying: \(String(describing: error), privacy: .public)")
            startLoop()
            throw error
        }
    }

    private func startLoop() {
        loop = Task { [weak self] in
            while true {
                do {
                    try await Task.sleep(for: .seconds(2))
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

    private func loopTick() {
        // The loop may have been cancelled while it waited to enter the actor.
        guard !Task.isCancelled else { return }
        guard mode != .automatic else {
            // Only a failed handback keeps the loop running without a mode.
            do {
                try Self.restoreFirmwareControl()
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
        let snapshot = reader.snapshot()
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
            do {
                if let target {
                    try writer.hold(fan: fan.id, rpm: target)
                    held.insert(fan.id)
                } else if held.contains(fan.id) || !fan.isSystemControlled {
                    try writer.restoreAutomatic(fan: fan.id)
                    held.remove(fan.id)
                }
            } catch {
                firstError = firstError ?? error
            }
        }
        // A held fan that dropped out of the snapshot (its speed key failed to read) still goes back.
        for id in held.subtracting(snapshot.fans.map(\.id)) {
            do {
                try writer.restoreAutomatic(fan: id)
                held.remove(id)
            } catch {
                firstError = firstError ?? error
            }
        }
        if let firstError { throw firstError }
    }
}
