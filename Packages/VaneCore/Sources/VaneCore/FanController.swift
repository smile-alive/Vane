import Foundation

/// Runs a fan mode in the privileged helper: re-evaluates targets every few
/// seconds and returns every fan to firmware control when the mode ends.
public actor FanController {
    private let reader: ThermalReader
    private let writer: FanWriter
    private var mode = FanMode.automatic
    private var customRPM: Double?
    private var owner: ObjectIdentifier?
    private var loop: Task<Void, Never>?

    public init() throws(SMCError) {
        reader = try ThermalReader()
        writer = FanWriter(smc: try SMC())
    }

    /// Applies `mode` on behalf of `owner` (the XPC connection that asked). `customRPM` drives `.custom`.
    public func apply(_ mode: FanMode, customRPM: Double? = nil, owner: ObjectIdentifier) throws(FanControlError) {
        self.mode = mode
        self.customRPM = customRPM
        self.owner = mode == .automatic ? nil : owner
        loop?.cancel()
        loop = nil
        guard mode != .automatic else {
            restoreAll()
            return
        }
        // The first tick runs inline so a rejected write reaches the app as an error.
        try tick()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                try? await self?.tick()
            }
        }
    }

    /// The app that set the mode went away (quit, crash, lost connection).
    public func connectionClosed(_ connection: ObjectIdentifier) {
        guard connection == owner else { return }
        try? apply(.automatic, owner: connection)
    }

    /// Hands every fan back to the firmware. Errors are ignored: this runs on
    /// startup and shutdown paths where there is nobody to report to. Synchronous and
    /// outside the actor so it also works from signal handlers and before the run loop starts.
    public nonisolated static func restoreFirmwareControl() {
        guard let smc = try? SMC() else { return }
        let writer = FanWriter(smc: smc)
        for fan in 0..<Int(smc.number("FNum") ?? 0) {
            try? writer.restoreAutomatic(fan: fan)
        }
    }

    private func restoreAll() {
        Self.restoreFirmwareControl()
    }

    private func tick() throws(FanControlError) {
        let snapshot = reader.snapshot()
        for fan in snapshot.fans {
            if let target = FanPolicy.target(
                for: mode, customRPM: customRPM, cpu: snapshot.cpuPeak, gpu: snapshot.gpuPeak,
                minimum: fan.minimumRPM, maximum: fan.maximumRPM)
            {
                try writer.hold(fan: fan.id, rpm: target)
            } else if !fan.isSystemControlled {
                try writer.restoreAutomatic(fan: fan.id)
            }
        }
    }
}
