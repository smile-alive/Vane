import Foundation
import Observation
import VaneCore
import os

@Observable
final class FanModeController {
    private(set) var mode = FanMode.automatic
    /// 0 对应所有风扇都支持的最低转速，不代表停转。
    private(set) var customSpeed: Double
    private(set) var isAwaitingApproval = false

    @ObservationIgnored private let helper: HelperConnection
    @ObservationIgnored private let speedRange: @MainActor () -> ClosedRange<Double>?
    @ObservationIgnored private let hasManualFans: @MainActor () -> Bool
    @ObservationIgnored private var latestRequest = 0
    @ObservationIgnored private let log = Logger(subsystem: HelperConstants.appIdentifier, category: "fan-mode")

    private static let customSpeedKey = "customSpeed"
    private static let modeKey = "fanMode"
    private static let defaultCustomSpeed = 0.4

    init(
        helper: HelperConnection, speedRange: @escaping @MainActor () -> ClosedRange<Double>?,
        hasManualFans: @escaping @MainActor () -> Bool
    ) {
        self.helper = helper
        self.speedRange = speedRange
        self.hasManualFans = hasManualFans
        let saved = UserDefaults.standard.object(forKey: Self.customSpeedKey) as? Double
        customSpeed = saved.map { min(max($0, 0), 1) } ?? Self.defaultCustomSpeed
        helper.onEnded = { [weak self] in self?.mode = .automatic }
    }

    /// 启动时不主动请求 helper 授权。
    func restoreSavedMode() {
        helper.refreshRegistration { [weak self] in
            guard let self,
                let saved = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(FanMode.init(rawValue:)),
                saved != .automatic, self.helper.isEnabled
            else { return }
            self.send(saved)
        }
    }

    func select(_ newMode: FanMode) {
        // helper 拒绝请求后，面板会切回自动。用户再点自动时仍要更新偏好。
        UserDefaults.standard.set(newMode.rawValue, forKey: Self.modeKey)
        if newMode == .automatic {
            // 没有连接时风扇也可能停在手动转速，例如交还前 App 就退出了。
            if helper.isConnected || helper.isEnabled && hasManualFans() {
                send(.automatic)
            } else {
                mode = .automatic
            }
            return
        }
        guard newMode != mode else { return }
        switch helper.prepare() {
        case .enabled: send(newMode)
        case .needsApproval: isAwaitingApproval = true
        case .unavailable: break
        }
    }

    var needsHandBack: Bool { helper.hasPendingWork }

    /// 退出前交还风扇，保留已选的模式供下次启动恢复。
    func handBack(then done: @escaping @MainActor () -> Void) {
        mode = .automatic
        // 更早请求的回复不能断开交还用的连接。
        latestRequest += 1
        helper.handBack(then: done)
    }

    func approvalRequestHandled() {
        isAwaitingApproval = false
    }

    func setCustomSpeed(_ speed: Double) {
        precondition((0...1).contains(speed), "the slider only produces shares of the fan range")
        guard speed != customSpeed else { return }
        customSpeed = speed
        UserDefaults.standard.set(speed, forKey: Self.customSpeedKey)
        if mode == .custom { send(.custom) }
    }

    private func send(_ newMode: FanMode) {
        var customRPM = 0.0
        if newMode == .custom {
            guard let range = speedRange() else {
                fail("no fan range to turn the custom speed into rpm")
                return
            }
            customRPM = FanPolicy.customRPM(share: customSpeed, in: range)
        }
        mode = newMode
        latestRequest += 1
        let request = latestRequest
        helper.send(newMode, customRPM: customRPM) { [weak self] error in
            guard let self else { return }
            // 连续调速时模式不变，断线切回自动时请求编号不变。
            guard self.latestRequest == request, self.mode == newMode else { return }
            if let error {
                self.fail("helper refused \(newMode.rawValue): \(error)")
            } else if newMode == .automatic {
                self.helper.disconnect()
            }
        }
    }

    private func fail(_ reason: String) {
        log.error("back to automatic: \(reason, privacy: .public)")
        mode = .automatic
        helper.disconnect()
    }
}
