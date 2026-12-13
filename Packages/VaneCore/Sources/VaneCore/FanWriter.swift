import Foundation

public enum FanControlError: Error, Equatable {
    case noModeKey(fan: Int)
    case noLimits(fan: Int)
    case noFanCount
    case shuttingDown
    case smc(SMCError)
}

public struct FanWriter {
    private let smc: SMC

    public init(smc: SMC) {
        self.smc = smc
    }

    // 刚切换模式时，固件可能暂时拒绝再次写入。
    public static let modeWriteRetry: Duration = .seconds(3)

    // M4 Max 使用 F0md，早期芯片使用 F0Md。
    public static func modeKeyCandidates(fan: Int) -> [String] {
        ["F\(fan)md", "F\(fan)Md"]
    }

    public func modeKey(fan: Int) -> String? {
        Self.modeKeyCandidates(fan: fan).first { (try? smc.read($0)) != nil }
    }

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

    public func restoreAutomatic(fan: Int) throws(FanControlError) {
        guard let modeKey = modeKey(fan: fan) else { throw .noModeKey(fan: fan) }
        do {
            try writeMode(modeKey, value: 0)
        } catch {
            throw .smc(error)
        }
    }

    private func writeMode(_ key: String, value: Double) throws(SMCError) {
        let deadline = ContinuousClock.now + Self.modeWriteRetry
        while true {
            do {
                try smc.write(key, number: value)
                return
            } catch {
                guard ContinuousClock.now < deadline else { throw error }
                Thread.sleep(forTimeInterval: 0.1)
            }
        }
    }
}
