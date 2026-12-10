import CryptoKit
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
            recordRegistration()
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
    ///
    /// A helper that is enabled but never answers gets registered again, and the mode fails: the panel
    /// returns to automatic and the user picks again. That happens when the app bundle that registered the
    /// helper was moved or deleted: the system keeps the registration as enabled, launchd can no longer find
    /// the executable, and messages wait forever. The mode is not resent after the repair, because the user
    /// may have picked another one meanwhile.
    func send(_ mode: FanMode, customRPM: Double, completion: @escaping @MainActor (String?) -> Void) {
        guard !isRegisteringAgain else {
            completion("the helper is being registered again")
            return
        }
        deliver(mode, customRPM: customRPM) { [weak self] outcome in
            guard let self else { return }
            switch outcome {
            case .answered(let error):
                completion(error)
            case .unreachable(let reason):
                let why = reason ?? "no reply from the helper"
                completion(why)
                guard self.service.status == .enabled, !self.isRegisteringAgain else { return }
                self.log.error("enabled helper is unreachable, registering it again: \(why, privacy: .public)")
                self.registerAgain()
            }
        }
    }

    private var isRegisteringAgain = false
    /// Counts messages sent, so a late reply can tell whether another message went out after it.
    private var sent = 0

    private enum Outcome {
        /// The helper replied: nil on success, or its reason for refusing.
        case answered(String?)
        /// The helper could not be reached or did not reply in time.
        case unreachable(String?)
    }

    /// One message's result, reported once: whichever of reply, error or timeout comes first wins.
    @MainActor private final class Delivery {
        private let done: @MainActor (Outcome) -> Void
        private(set) var isFinished = false
        var timeout: Task<Void, Never>?

        init(done: @escaping @MainActor (Outcome) -> Void) {
            self.done = done
        }

        func finish(_ outcome: Outcome) {
            guard !isFinished else { return }
            isFinished = true
            timeout?.cancel()
            done(outcome)
        }
    }

    /// launchd keeps a message for a helper it cannot spawn without ever failing it, so silence this long
    /// means the helper is not coming. A working helper can take a while when the firmware rejects writes:
    /// each mode write retries for 3 s, so a refused mode costs 3 s per fan to take and 3 s per fan to hand
    /// back, 18 s on a three-fan Mac Pro. 30 s also covers a command queued behind a quick one.
    private static let replyTimeout: Duration = .seconds(30)

    private func deliver(_ mode: FanMode, customRPM: Double, done: @escaping @MainActor (Outcome) -> Void) {
        sent += 1
        let delivery = Delivery(done: done)
        guard
            // XPC calls error handlers on its own queue. Without @Sendable the closure inherits main-actor
            // isolation from this method and the runtime isolation check traps when the handler fires.
            let proxy = makeConnection()?.remoteObjectProxyWithErrorHandler({ @Sendable error in
                Task { @MainActor in delivery.finish(.unreachable("connection failed: \(error.localizedDescription)")) }
            }) as? HelperProtocol
        else {
            delivery.finish(.unreachable("no connection to the helper"))
            return
        }
        let reply: @Sendable (String?) -> Void = { error in
            Task { @MainActor in delivery.finish(.answered(error)) }
        }
        if mode == .custom {
            proxy.setCustomSpeed(customRPM, reply: reply)
        } else {
            proxy.setMode(mode.rawValue, reply: reply)
        }
        delivery.timeout = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: Self.replyTimeout)
            } catch {
                return
            }
            guard !delivery.isFinished else { return }
            // Drop the stuck connection so the next message opens a fresh one.
            self?.disconnect()
            delivery.finish(.unreachable(nil))
        }
    }

    /// Registers the helper again when the registration was made from another helper than this app's, then
    /// calls `done`. The system keeps a registration's launchd settings until it is registered again, and
    /// launchd keeps the registered helper running across app updates, so without this an updated app keeps
    /// talking to the old helper with the old settings. Also repairs a registration whose app was moved.
    func refreshRegistration(then done: @escaping @MainActor () -> Void) {
        guard service.status == .enabled, let fingerprint = Self.helperFingerprint(),
            UserDefaults.standard.data(forKey: Self.registeredHelperKey) != fingerprint
        else {
            done()
            return
        }
        log.notice("the registered helper is not this app's, registering it again")
        registerAgain(then: done)
    }

    private static let registeredHelperKey = "registeredHelper"

    /// Identifies the helper this app would register: where the app is, and its launchd plist and executable.
    private static func helperFingerprint() -> Data? {
        let contents = Bundle.main.bundleURL.appending(path: "Contents")
        guard
            let plist = try? Data(
                contentsOf: contents.appending(path: "Library/LaunchDaemons/\(HelperConstants.launchdPlistName)")),
            let executable = try? Data(contentsOf: contents.appending(path: "MacOS/VaneHelper"))
        else {
            Logger(subsystem: "app.vane.Vane", category: "helper-connection")
                .fault("the app bundle has no helper plist or executable")
            return nil
        }
        return Data(SHA256.hash(data: Data(Bundle.main.bundleURL.path.utf8) + plist + executable))
    }

    private func recordRegistration() {
        UserDefaults.standard.set(Self.helperFingerprint(), forKey: Self.registeredHelperKey)
    }

    /// Replaces the helper's registration with one that points at this app bundle. Modes sent meanwhile fail
    /// at once rather than reaching a registration that is being replaced.
    private func registerAgain(then done: @escaping @MainActor () -> Void = {}) {
        isRegisteringAgain = true
        disconnect()
        Task { @MainActor in
            defer {
                isRegisteringAgain = false
                done()
            }
            do {
                try await service.unregister()
            } catch {
                log.error("unregistering the helper failed: \(error.localizedDescription, privacy: .public)")
                return
            }
            // Right after unregister(), Background Task Management still reports the item as enabled to register(),
            // which then leaves it alone and is refused because the item is disabled after all (EPERM). The item
            // reads as disabled only after BTM saves its store, seconds later and later still while requests keep
            // coming, so retry with growing pauses: 32 s in all, well past the delays seen on macOS 27.
            var pauses: [Duration] = [.seconds(1), .seconds(2), .seconds(3), .seconds(5), .seconds(8), .seconds(13)]
            var attempt = 1
            while true {
                do {
                    try service.register()
                    break
                } catch {
                    // register() also throws when the user has to approve the new registration.
                    if service.status == .requiresApproval { break }
                    guard !pauses.isEmpty else {
                        log.error(
                            "registering the helper again failed: \(error.localizedDescription, privacy: .public)")
                        return
                    }
                    attempt += 1
                    try? await Task.sleep(for: pauses.removeFirst())
                }
            }
            if attempt > 1 { log.notice("helper registered again on attempt \(attempt)") }
            recordRegistration()
            log.notice("helper registered again, status \(String(describing: self.service.status), privacy: .public)")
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
        let sentBefore = sent
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in
                // A mode picked after the crash went out on this connection; dropping it would end that mode.
                guard let self, self.sent == sentBefore, let current = self.connection,
                    ObjectIdentifier(current) == id
                else { return }
                self.disconnect()
            }
        }
        onEnded?()
    }

    private func connectionEnded(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        self.connection = nil
        onEnded?()
    }
}
