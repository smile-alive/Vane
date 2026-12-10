import Foundation
import Observation
import VaneCore
import os

/// The fan mode the panel shows and the user's choices behind it. When the helper can't take a mode, the
/// panel simply returns to automatic; the reason goes to the log
/// (`log show --predicate 'subsystem == "app.vane.Vane"'`), not to the user.
@MainActor
@Observable
final class FanModeController {
    private(set) var mode = FanMode.automatic
    /// The custom mode's fixed speed as a share of the range every fan supports: 0 is the slowest speed
    /// (fans never stop), 1 the fastest. Set with the panel's slider and saved across launches.
    private(set) var customSpeed: Double
    /// Set when a mode needs the user to allow the helper in System Settings; the UI asks and clears it.
    private(set) var isAwaitingApproval = false

    @ObservationIgnored private let helper: HelperConnection
    @ObservationIgnored private let speedRange: @MainActor () -> ClosedRange<Double>?
    @ObservationIgnored private let log = Logger(subsystem: "app.vane.Vane", category: "fan-mode")

    private static let customSpeedKey = "customSpeed"
    private static let modeKey = "fanMode"
    private static let defaultCustomSpeed = 0.4

    /// `speedRange` gives the speeds every fan supports, which turns `customSpeed` into the rpm the helper takes.
    init(helper: HelperConnection, speedRange: @escaping @MainActor () -> ClosedRange<Double>?) {
        self.helper = helper
        self.speedRange = speedRange
        let saved = UserDefaults.standard.object(forKey: Self.customSpeedKey) as? Double
        customSpeed = saved.map { min(max($0, 0), 1) } ?? Self.defaultCustomSpeed
        helper.onEnded = { [weak self] in self?.mode = .automatic }
    }

    /// Brings the helper's registration up to date, then puts the fans back in the mode the user last chose.
    /// Runs at launch, so it never registers a helper that isn't registered yet or asks for approval: if the
    /// helper isn't already enabled, launch stays automatic.
    func restoreSavedMode() {
        // After the refresh: a mode sent before it would reach the helper that is being replaced.
        helper.refreshRegistration { [weak self] in
            guard let self,
                let saved = UserDefaults.standard.string(forKey: Self.modeKey).flatMap(FanMode.init(rawValue:)),
                saved != .automatic, self.helper.isEnabled
            else { return }
            self.send(saved)
        }
    }

    /// The user's choice. It is saved even if the helper refuses it, so the next launch tries again.
    func select(_ newMode: FanMode) {
        guard newMode != mode else { return }
        UserDefaults.standard.set(newMode.rawValue, forKey: Self.modeKey)
        if newMode == .automatic {
            // With no connection nothing is held: the helper hands fans back when its client goes.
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

    /// Saves the speed and, while the custom mode runs, sends it to the helper at once.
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
        helper.send(newMode, customRPM: customRPM) { [weak self] error in
            guard let self else { return }
            // A reply only counts if no other mode was picked while it was on its way.
            guard self.mode == newMode else { return }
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
