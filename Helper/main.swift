// Privileged helper: a launchd daemon (registered by the app through SMAppService)
// that owns all SMC writes. It accepts XPC connections only from the Vane app
// signed by the same team, and returns fans to macOS whenever the app goes away.
import Foundation
import VaneCore
import os

let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "helper")

/// Everything a client asks for, in the order it arrived. One consumer feeds these to the controller, so a
/// mode and the disconnect right after it can never reach the actor in the wrong order.
enum Command: Sendable {
    case apply(FanMode, customRPM: Double?, owner: FanController.Owner, reply: @Sendable (String?) -> Void)
    case closed(FanController.Owner)
}

/// Open client connections by owner, so the controller can drop a client whose mode it had to give up.
/// Unchecked because NSXPCConnection isn't Sendable; every access to the dictionary goes through `lock`.
final class Clients: @unchecked Sendable {
    private let lock = NSLock()
    private var next: FanController.Owner = 0
    private var connections: [FanController.Owner: NSXPCConnection] = [:]

    func add(_ connection: NSXPCConnection) -> FanController.Owner {
        lock.withLock {
            next += 1
            connections[next] = connection
            return next
        }
    }

    func remove(_ owner: FanController.Owner) {
        lock.withLock { _ = connections.removeValue(forKey: owner) }
    }

    /// Invalidating the connection tells the app its mode ended, so its panel returns to automatic.
    func drop(_ owner: FanController.Owner) {
        lock.withLock { connections[owner] }?.invalidate()
    }
}

/// The object one client talks to. It only validates and queues; the controller does the work.
final class ClientSession: NSObject, HelperProtocol {
    private let owner: FanController.Owner
    private let commands: AsyncStream<Command>.Continuation

    init(owner: FanController.Owner, commands: AsyncStream<Command>.Continuation) {
        self.owner = owner
        self.commands = commands
    }

    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void) {
        guard let mode = FanMode(rawValue: mode), mode != .custom else {
            reply("unknown mode \(mode)")
            return
        }
        commands.yield(.apply(mode, customRPM: nil, owner: owner, reply: reply))
    }

    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void) {
        // The value comes from another process; FanPolicy clamps it to the fan limits, NaN and infinity are refused here.
        guard rpm.isFinite, rpm > 0 else {
            reply("invalid fan speed \(rpm)")
            return
        }
        commands.yield(.apply(.custom, customRPM: rpm, owner: owner, reply: reply))
    }
}

final class Listener: NSObject, NSXPCListenerDelegate {
    private let clients: Clients
    private let commands: AsyncStream<Command>.Continuation

    init(clients: Clients, commands: AsyncStream<Command>.Continuation) {
        self.clients = clients
        self.commands = commands
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        let owner = clients.add(connection)
        let commands = commands
        connection.exportedInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.exportedObject = ClientSession(owner: owner, commands: commands)
        connection.invalidationHandler = { commands.yield(.closed(owner)) }
        connection.resume()
        return true
    }
}

guard let requirement = CodeSigning.requirement(for: HelperConstants.appIdentifier) else {
    log.fault("helper is not signed with a Team ID; refusing to run")
    exit(1)
}

// A previous helper may have crashed while holding fans; start from firmware control.
// Top-level code stays synchronous: an `await` here makes main async, and
// dispatchMain() then traps.
do {
    try FanController.restoreFirmwareControl()
} catch {
    log.error("handback at startup failed: \(String(describing: error), privacy: .public)")
}

let clients = Clients()
let controller: FanController
do {
    controller = try FanController(onAbandon: { [clients] owner in clients.drop(owner) })
} catch {
    log.fault("cannot open AppleSMC: \(String(describing: error), privacy: .public)")
    exit(1)
}

let (commands, continuation) = AsyncStream.makeStream(of: Command.self)
Task { [controller, clients] in
    for await command in commands {
        switch command {
        case let .apply(mode, customRPM, owner, reply):
            do {
                try await controller.apply(mode, customRPM: customRPM, owner: owner)
                log.notice("mode \(mode.rawValue, privacy: .public)")
                reply(nil)
            } catch {
                log.error("mode \(mode.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                reply(String(describing: error))
            }
        case let .closed(owner):
            clients.remove(owner)
            await controller.connectionClosed(owner)
        }
    }
}

let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
terminate.setEventHandler { [controller] in
    Task {
        await controller.shutdown()
        exit(0)
    }
}
terminate.resume()

let listener = NSXPCListener(machServiceName: HelperConstants.machServiceName)
let delegate = Listener(clients: clients, commands: continuation)
listener.setConnectionCodeSigningRequirement(requirement)
listener.delegate = delegate
listener.resume()
log.notice("listening")
dispatchMain()
