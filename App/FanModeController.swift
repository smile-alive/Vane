import Foundation
import Observation
import VaneCore
import os

/// 管理当前风扇模式并保存用户选择。helper 拒绝模式时，控制器切回自动模式，
/// 并将原因写入系统日志而不弹窗。用 `log show --predicate 'subsystem == "app.vane.Vane"'` 查看日志。
@MainActor
@Observable
final class FanModeController {
    private(set) var mode = FanMode.automatic
    /// 自定义模式的固定转速，按所有风扇共同转速范围的比例表示。因风扇不会停转，0 对应最低转速，
    /// 1 对应最高转速。面板滑块更新该值并跨启动保存。
    private(set) var customSpeed: Double
    /// 选中的模式需要在系统设置中批准 helper 时设为 true。UI 提示用户后将其复位。
    private(set) var isAwaitingApproval = false

    @ObservationIgnored private let helper: HelperConnection
    @ObservationIgnored private let speedRange: @MainActor () -> ClosedRange<Double>?
    @ObservationIgnored private var latestRequest = 0
    @ObservationIgnored private let log = Logger(subsystem: HelperConstants.appIdentifier, category: "fan-mode")

    private static let customSpeedKey = "customSpeed"
    private static let modeKey = "fanMode"
    private static let defaultCustomSpeed = 0.4

    /// 传入返回所有风扇共同转速范围的 `speedRange` 闭包，把 `customSpeed` 换算为发给 helper 的 RPM。
    init(helper: HelperConnection, speedRange: @escaping @MainActor () -> ClosedRange<Double>?) {
        self.helper = helper
        self.speedRange = speedRange
        let saved = UserDefaults.standard.object(forKey: Self.customSpeedKey) as? Double
        customSpeed = saved.map { min(max($0, 0), 1) } ?? Self.defaultCustomSpeed
        helper.onEnded = { [weak self] in self?.mode = .automatic }
    }

    /// 刷新 helper 注册状态并恢复上次选择的模式。仅在启动时运行，不注册新 helper，也不请求批准。
    /// 若 helper 尚未启用，风扇保持自动模式。
    func restoreSavedMode() {
        // 等刷新完成后再发模式，避免发给即将替换的旧 helper。
        helper.refreshRegistration { [weak self] in
            guard let self,
                let saved = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(FanMode.init(rawValue:)),
                saved != .automatic, self.helper.isEnabled
            else { return }
            self.send(saved)
        }
    }

    /// 应用用户选择的模式。即使 helper 拒绝也会保存选择，以便下次启动重试。
    func select(_ newMode: FanMode) {
        // helper 拒绝请求后，面板会切回自动。用户再点自动时仍要更新偏好。
        UserDefaults.standard.set(newMode.rawValue, forKey: Self.modeKey)
        guard newMode != mode else { return }
        if newMode == .automatic {
            // 没有活跃连接时，helper 已将风扇控制权交还 macOS。
            if helper.isConnected { send(.automatic) } else { mode = .automatic }
            return
        }
        switch helper.prepare() {
        case .enabled: send(newMode)
        case .needsApproval: isAwaitingApproval = true
        case .unavailable: break
        }
    }

    func approvalRequestHandled() {
        isAwaitingApproval = false
    }

    /// 保存自定义转速，若当前正处于自定义模式则立即发送给 helper。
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
