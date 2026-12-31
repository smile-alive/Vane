import Foundation
import VaneCore
import os

let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "helper")

// 同一个任务按顺序处理命令，防止断开事件先于模式请求到达控制器。
enum Command: Sendable {
    case apply(FanMode, customRPM: Double?, owner: FanController.Owner, reply: @Sendable (String?) -> Void)
    case closed(FanController.Owner)
}

// NSXPCConnection 不符合 Sendable，访问连接表和分配编号都要持锁。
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

    // 断开连接，通知 App 切回自动模式。
    func drop(_ owner: FanController.Owner) {
        lock.withLock { connections[owner] }?.invalidate()
    }
}

final class ClientSession: NSObject, HelperProtocol {
    private let owner: FanController.Owner
    private let commands: AsyncStream<Command>.Continuation

    init(owner: FanController.Owner, commands: AsyncStream<Command>.Continuation) {
        self.owner = owner
        self.commands = commands
    }

    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void) {
        guard let mode = FanPolicy.requestedMode(mode) else {
            reply("unknown mode \(mode)")
            return
        }
        commands.yield(.apply(mode, customRPM: nil, owner: owner, reply: reply))
    }

    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void) {
        guard FanPolicy.isValidRPM(rpm) else {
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
    // 非零退出会让 launchd 每 10 秒重启一次，而重启解决不了签名问题。
    exit(0)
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
// 顶层 await 会让 main 变成异步入口，调用 dispatchMain() 时会崩溃。
Task { [controller, clients] in
    await controller.startFromFirmwareControl()
    for await command in commands {
        switch command {
        case .apply(let mode, let customRPM, let owner, let reply):
            do {
                try await controller.apply(mode, customRPM: customRPM, owner: owner)
                log.notice("mode \(mode.rawValue, privacy: .public)")
                reply(nil)
            } catch {
                log.error(
                    "mode \(mode.rawValue, privacy: .public) failed: \(String(describing: error), privacy: .public)")
                reply(String(describing: error))
            }
        case .closed(let owner):
            clients.remove(owner)
            await controller.connectionClosed(owner)
        }
    }
}

let terminate = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
signal(SIGTERM, SIG_IGN)
terminate.setEventHandler { [controller] in
    // launchd 的退出时限包含等待 actor 的时间。
    let receivedAt = ContinuousClock.now
    Task {
        await controller.shutdown(receivedAt: receivedAt)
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
