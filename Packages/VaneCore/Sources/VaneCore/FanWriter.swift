import Foundation

public enum FanControlError: Error, Equatable {
    case noModeKey(fan: Int)
    case noLimits(fan: Int)
    case noFanCount
    case shuttingDown
    case smc(SMCError)
}

/// 在固件自动控制与固定目标转速之间切换风扇。写入需要 root 权限。
public struct FanWriter {
    private let smc: SMC

    public init(smc: SMC) {
        self.smc = smc
    }

    /// 返回指定 `fan` 的 SMC 模式 key，M4 Max 上为 `"F0md"`，早期芯片上为 `"F0Md"`。
    public func modeKey(fan: Int) -> String? {
        ["F\(fan)md", "F\(fan)Md"].first { (try? smc.read($0)) != nil }
    }

    /// 将 `fan` 切出固件控制并维持在 `rpm`，转速夹紧在固件最小与最大转速之间。
    /// 任一上下限无法读取时抛出错误，成功时返回实际写入 SMC 的目标转速。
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

    /// 将 `fan` 交还固件温控。
    public func restoreAutomatic(fan: Int) throws(FanControlError) {
        guard let modeKey = modeKey(fan: fan) else { throw .noModeKey(fan: fan) }
        do {
            try writeMode(modeKey, value: 0)
        } catch {
            throw .smc(error)
        }
    }

    /// 最多重试 3 秒写入模式 key，因为固件在刚切换过模式后可能会短暂拒绝再次修改。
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
