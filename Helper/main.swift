// 应用通过 SMAppService 将此特权辅助进程注册为 launchd 守护进程。
// 它执行所有 SMC 写入，只接受同一团队签名的 Vane 应用的 XPC 连接。应用断开后，它将风扇交还 macOS。
import Foundation
import VaneCore
import os

let log = Logger(subsystem: HelperConstants.helperIdentifier, category: "helper")

/// 按到达顺序排队的客户端请求。单个消费者按顺序将请求发给控制器，
/// 模式切换与紧随其后的断开事件因此按原顺序到达 actor。
enum Command: Sendable {
    case apply(FanMode, customRPM: Double?, owner: FanController.Owner, reply: @Sendable (String?) -> Void)
    case closed(FanController.Owner)
}

/// 按 owner 追踪活跃客户端连接，控制器在模式结束时通过它断开对应客户端。
/// 因 `NSXPCConnection` 非 `Sendable` 而标记 `@unchecked Sendable`，`lock` 保护所有字典访问。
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

    /// 使连接失效，应用据此检测到模式已结束，并将面板恢复为自动。
    func drop(_ owner: FanController.Owner) {
        lock.withLock { connections[owner] }?.invalidate()
    }
}

/// 为单个客户端连接导出 `HelperProtocol`，校验输入并将命令加入控制器队列。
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
        // 该值来自外部进程。FanPolicy 会将其限制在风扇上下限内，此处先拒绝 NaN 和无穷大。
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

let clients = Clients()
let controller: FanController
do {
    controller = try FanController(onAbandon: { [clients] owner in clients.drop(owner) })
} catch {
    log.fault("cannot open AppleSMC: \(String(describing: error), privacy: .public)")
    exit(1)
}

let (commands, continuation) = AsyncStream.makeStream(of: Command.self)
// 顶层代码必须保持同步。此处使用 `await` 会让 main 变为 async，导致 dispatchMain() 触发 trap。
Task { [controller, clients] in
    // 处理命令前先恢复固件控制，stream 会缓冲期间到达的命令。
    await controller.startFromFirmwareControl()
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
