import Foundation
import ServiceManagement
import VaneCore
import os

/// The app's side of the privileged helper: registration with SMAppService and the XPC connection.
/// Knows nothing about modes beyond passing them on.
@MainActor
final class HelperConnection {
    enum Status {
        case enabled
        case needsApproval
        case unavailable
    }

    /// The connection ended: the helper hands fans back when its client goes, so the mode is over.
    var onEnded: (() -> Void)?

    private var connection: NSXPCConnection?
    private let log = Logger(subsystem: "app.vane.Vane", category: "helper-connection")
    private let service = SMAppService.daemon(plistName: HelperConstants.launchdPlistName)

    var isConnected: Bool { connection != nil }

    /// The helper's state without side effects, for restoring a mode at launch without prompting.
    var isEnabled: Bool { service.status == .enabled }

    /// Registers the helper when needed and reports whether it can take a mode.
    func prepare() -> Status {
        if service.status == .notRegistered || service.status == .notFound {
            do {
                try service.register()
            } catch {
                // register() also throws when the user still has to approve; status tells which.
                if service.status != .requiresApproval {
                    log.error("registration failed: \(error.localizedDescription, privacy: .public)")
                    return .unavailable
                }
            }
        }
        switch service.status {
        case .enabled:
            return .enabled
        case .requiresApproval:
            return .needsApproval
        default:
            log.error("helper unavailable, status \(String(describing: self.service.status), privacy: .public)")
            return .unavailable
        }
    }

    /// Sends a mode; `customRPM` is used for `.custom`. `completion` gets nil on success or the reason.
    func send(_ mode: FanMode, customRPM: Double, completion: @escaping @MainActor (String?) -> Void) {
        guard
            // XPC calls error handlers on its own queue. Without @Sendable the closure inherits main-actor
            // isolation from this method and the runtime isolation check traps when the handler fires.
            let proxy = makeConnection()?.remoteObjectProxyWithErrorHandler({ @Sendable error in
                Task { @MainActor in completion("connection failed: \(error.localizedDescription)") }
            }) as? HelperProtocol
        else {
            completion("no connection to the helper")
            return
        }
        let reply: @Sendable (String?) -> Void = { error in
            Task { @MainActor in completion(error) }
        }
        if mode == .custom {
            proxy.setCustomSpeed(customRPM, reply: reply)
        } else {
            proxy.setMode(mode.rawValue, reply: reply)
        }
    }

    /// Forgets the connection at once, so a mode picked right after this opens a fresh one instead of reusing
    /// a connection that is already being torn down.
    func disconnect() {
        let ending = connection
        connection = nil
        ending?.invalidate()
    }

    private func makeConnection() -> NSXPCConnection? {
        if let connection { return connection }
        guard let requirement = CodeSigning.requirement(for: HelperConstants.helperIdentifier) else {
            log.error("this build has no developer signature, so the helper can't verify it")
            return nil
        }
        let connection = NSXPCConnection(machServiceName: HelperConstants.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.setCodeSigningRequirement(requirement)
        // Handlers carry the connection's identity: one that arrives after disconnect() or for an older
        // connection must not end the current one.
        let id = ObjectIdentifier(connection)
        connection.invalidationHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.connectionEnded(id) }
        }
        connection.interruptionHandler = { @Sendable [weak self] in
            Task { @MainActor in self?.helperExited(id) }
        }
        connection.resume()
        self.connection = connection
        return connection
    }

    /// The helper died while it may have been holding fans. launchd does not relaunch it
    /// after every kind of exit, so send a message: that starts a fresh helper, whose
    /// startup restores firmware control, and the explicit mode makes sure of it.
    private func helperExited(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in } as? HelperProtocol
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in self?.disconnect() }
        }
        onEnded?()
    }

    private func connectionEnded(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        self.connection = nil
        onEnded?()
    }
}
