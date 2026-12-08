// Privileged helper: a launchd daemon (registered by the app through SMAppService)
// that owns all SMC writes. It accepts XPC connections only from the Vane app
// signed by the same team, and returns fans to macOS whenever the app goes away.
import Foundation
import VaneCore
import os

let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "helper")

final class HelperService: NSObject, NSXPCListenerDelegate, HelperProtocol {
    private let controller: FanController

    init(controller: FanController) {
        self.controller = controller
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let id = ObjectIdentifier(connection)
        let controller = controller
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = self
        connection.invalidationHandler = {
            Task { await controller.connectionClosed(id) }
        }
        connection.resume()
        return true
    }

    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void) {
        guard let mode = FanMode(rawValue: mode), mode != .custom else {
            reply("unknown mode \(mode)")
            return
        }
        apply(mode, customRPM: nil, reply: reply)
    }

    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void) {
        // The value comes from another process; FanPolicy clamps it to the fan limits, NaN and infinity are refused here.
        guard rpm.isFinite, rpm > 0 else {
            reply("invalid fan speed \(rpm)")
            return
        }
        apply(.custom, customRPM: rpm, reply: reply)
    }

    private func apply(_ mode: FanMode, customRPM: Double?, reply: @escaping @Sendable (String?) -> Void) {
        guard let connection = NSXPCConnection.current() else {
            reply("no XPC connection")
            return
        }
        let id = ObjectIdentifier(connection)
        let controller = controller
        Task {
            do {
                try await controller.apply(mode, customRPM: customRPM, owner: id)
                log.notice("mode \(mode.rawValue, privacy: .public)")
                reply(nil)
            } catch {
                log.error("mode \(mode.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                reply(String(describing: error))
            }
        }
    }
}

guard let requirement = CodeSigning.requirement(for: HelperConstants.appIdentifier) else {
    log.fault("helper is not signed with a Team ID; refusing to run")
    exit(1)
}

let controller: FanController
do {
    controller = try FanController()
} catch {
    log.fault("cannot open AppleSMC: \(String(describing: error), privacy: .public)")
    exit(1)
}

// A previous helper may have crashed while holding fans; start from firmware control.
// Top-level code stays synchronous: an `await` here makes main async, and
// dispatchMain() then traps.
FanController.restoreFirmwareControl()

let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
terminate.setEventHandler {
    FanController.restoreFirmwareControl()
    exit(0)
}
terminate.resume()

let service = HelperService(controller: controller)
let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = service
listener.resume()
log.notice("listening")
dispatchMain()
