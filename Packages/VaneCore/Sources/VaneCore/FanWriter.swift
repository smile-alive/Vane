import Foundation

public enum FanControlError: Error, Equatable {
    case noModeKey(fan: Int)
    case noLimits(fan: Int)
    case noFanCount
    case shuttingDown
    case smc(SMCError)
}

/// Switches fans between firmware control and a fixed target speed. Needs root.
public struct FanWriter {
    private let smc: SMC

    public init(smc: SMC) {
        self.smc = smc
    }

    /// Mode key of `fan`: "F0md" on M4 Max, "F0Md" on earlier chips.
    public func modeKey(fan: Int) -> String? {
        ["F\(fan)md", "F\(fan)Md"].first { (try? smc.read($0)) != nil }
    }

    /// Takes `fan` out of firmware control and holds it at `rpm`, clamped to the
    /// firmware's own minimum and maximum so the fan is never driven below a safe speed.
    /// Refuses when either limit can't be read. Returns the target actually written.
    @discardableResult
    public func hold(fan: Int, rpm: Double) throws(FanControlError) -> Double {
        guard let modeKey = modeKey(fan: fan) else { throw .noModeKey(fan: fan) }
        guard let minimum = smc.number("F\(fan)Mn"), let maximum = smc.number("F\(fan)Mx"), minimum > 0,
            maximum > minimum
        else { throw .noLimits(fan: fan) }
        let target = min(max(rpm, minimum), maximum)
        do {
            try writeMode(modeKey, value: 1)
            try smc.write("F\(fan)Tg", number: target)
        } catch {
            throw .smc(error)
        }
        return target
    }

    /// Hands `fan` back to the firmware's thermal control.
    public func restoreAutomatic(fan: Int) throws(FanControlError) {
        guard let modeKey = modeKey(fan: fan) else { throw .noModeKey(fan: fan) }
        do {
            try writeMode(modeKey, value: 0)
        } catch {
            throw .smc(error)
        }
    }

    /// The firmware can reject a mode change for a moment after another one;
    /// reference implementations retry for several seconds, this retries for up to 3.
    private func writeMode(_ key: String, value: Double) throws(SMCError) {
        let deadline = Date.now.addingTimeInterval(3)
        while true {
            do {
                try smc.write(key, number: value)
                return
            } catch {
                guard Date.now < deadline else { throw error }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }
}
