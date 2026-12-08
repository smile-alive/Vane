import AppKit
import Observation
import ServiceManagement
import VaneCore
import os

/// Talks to the privileged helper: registers it, asks for approval, sends modes.
/// When the helper can't take a mode, the panel simply returns to automatic; the reason goes to the log
/// (`log show --predicate 'subsystem == "app.vane.Vane"'`), not to the user.
@MainActor
@Observable
final class FanModeController {
    private(set) var mode = FanMode.automatic
    /// The custom mode's fixed speed as a share of the range every fan supports: 0 is the slowest speed
    /// (fans never stop), 1 the fastest. Set with the panel's slider and saved across launches; the selected
    /// mode is not, so launch stays automatic.
    private(set) var customSpeed: Double

    @ObservationIgnored private var connection: NSXPCConnection?
    @ObservationIgnored private let log = Logger(subsystem: "app.vane.Vane", category: "fan-mode")
    @ObservationIgnored private let service = SMAppService.daemon(plistName: HelperConstants.launchdPlistName)
    @ObservationIgnored private let speedRange: @MainActor () -> ClosedRange<Double>?

    private static let customSpeedKey = "customSpeed"
    private static let defaultCustomSpeed = 0.4

    /// `speedRange` gives the speeds every fan supports, which turns `customSpeed` into the rpm the helper takes.
    init(speedRange: @escaping @MainActor () -> ClosedRange<Double>?) {
        self.speedRange = speedRange
        let saved = UserDefaults.standard.object(forKey: Self.customSpeedKey) as? Double
        customSpeed = saved.map { min(max($0, 0), 1) } ?? Self.defaultCustomSpeed
    }

    /// Saves the speed and, while the custom mode runs, sends it to the helper at once.
    func setCustomSpeed(_ speed: Double) {
        precondition((0...1).contains(speed), "the slider only produces shares of the fan range")
        guard speed != customSpeed else { return }
        customSpeed = speed
        UserDefaults.standard.set(speed, forKey: Self.customSpeedKey)
        if mode == .custom { send(.custom) }
    }

    func select(_ newMode: FanMode) {
        guard newMode != mode else { return }
        if newMode != .automatic {
            guard helperIsEnabled() else { return }
        } else if connection == nil {
            // Nothing is held: the helper hands fans back when its client disconnects.
            setMode(.automatic)
            return
        }
        send(newMode)
    }

    private func helperIsEnabled() -> Bool {
        if service.status == .notRegistered || service.status == .notFound {
            do {
                try service.register()
            } catch {
                // register() also throws when the user still has to approve; status tells which.
                if service.status != .requiresApproval {
                    log.error("helper registration failed: \(error.localizedDescription, privacy: .public)")
                    return false
                }
            }
        }
        switch service.status {
        case .enabled:
            return true
        case .requiresApproval:
            askForApproval()
            return false
        default:
            log.error("helper unavailable, status \(String(describing: self.service.status), privacy: .public)")
            return false
        }
    }

    private func askForApproval() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Vane needs your permission to control the fans")
        alert.informativeText = String(
            localized:
                "Allow Vane to run in the background in System Settings > General > Login Items & Extensions. Reading temperatures and fan speeds doesn't need this."
        )
        alert.addButton(withTitle: String(localized: "Open System Settings"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func send(_ newMode: FanMode) {
        var customRPM = 0.0
        if newMode == .custom {
            guard let range = speedRange() else {
                fail("no fan range to turn the custom speed into rpm")
                return
            }
            customRPM = range.lowerBound + customSpeed * (range.upperBound - range.lowerBound)
        }
        guard
            // XPC calls error handlers on its own queue. Without @Sendable the closure inherits main-actor
            // isolation from this method and the runtime isolation check traps when the handler fires.
            let proxy = makeConnection()?.remoteObjectProxyWithErrorHandler({ @Sendable [weak self] error in
                Task { @MainActor in self?.fail("helper connection failed: \(error.localizedDescription)") }
            }) as? HelperProtocol
        else { return }
        setMode(newMode)
        let reply: @Sendable (String?) -> Void = { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.fail("helper refused \(newMode.rawValue): \(error)")
                } else if newMode == .automatic {
                    self.connection?.invalidate()
                }
            }
        }
        if newMode == .custom {
            proxy.setCustomSpeed(customRPM, reply: reply)
        } else {
            proxy.setMode(newMode.rawValue, reply: reply)
        }
    }

    private func makeConnection() -> NSXPCConnection? {
        if let connection { return connection }
        guard let requirement = CodeSigning.requirement(for: HelperConstants.helperIdentifier) else {
            fail("this build has no developer signature, so the helper can't verify it")
            return nil
        }
        let connection = NSXPCConnection(machServiceName: HelperConstants.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.setCodeSigningRequirement(requirement)
        connection.invalidationHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.connectionEnded() }
        }
        connection.interruptionHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.helperExited() }
        }
        connection.resume()
        self.connection = connection
        return connection
    }

    /// The helper died while it may have been holding fans. launchd does not relaunch it
    /// after every kind of exit, so send a message: that starts a fresh helper, whose
    /// startup restores firmware control, and the explicit mode makes sure of it.
    private func helperExited() {
        guard let connection else { return }
        let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in } as? HelperProtocol
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in self?.connection?.invalidate() }
        }
        setMode(.automatic)
    }

    /// The fans are back under firmware control; the panel header shows that, so no message.
    private func connectionEnded() {
        connection = nil
        setMode(.automatic)
    }

    private func fail(_ reason: String) {
        log.error("back to automatic: \(reason, privacy: .public)")
        setMode(.automatic)
        connection?.invalidate()
    }

    private func setMode(_ newMode: FanMode) {
        mode = newMode
    }
}

extension [Fan] {
    /// The speeds every fan supports, so one custom speed is one each fan really runs at.
    var commonSpeedRange: ClosedRange<Double>? {
        guard let low = map(\.minimumRPM).max(), let high = map(\.maximumRPM).min(), low < high else { return nil }
        return low...high
    }
}
