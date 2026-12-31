import CryptoKit
import Foundation
import ServiceManagement
import VaneCore
import os

final class HelperConnection {
    enum Status {
        case enabled
        case needsApproval
        case unavailable
    }

    /// App 主动断开连接时不会触发 onEnded。
    var onEnded: (() -> Void)?

    private var connection: NSXPCConnection?
    private static let log = Logger(subsystem: HelperConstants.appIdentifier, category: "helper-connection")
    private var log: Logger { Self.log }
    private let service = SMAppService.daemon(plistName: HelperConstants.launchdPlistName)

    var isConnected: Bool { connection != nil }
    var isEnabled: Bool { service.status == .enabled }
    var hasPendingWork: Bool { isConnected || isRegisteringAgain }

    func prepare() -> Status {
        // 重新注册途中抢先注册，会让它的注册一直失败，新 helper 就不会启动。
        if !isRegisteringAgain, service.status == .notRegistered || service.status == .notFound {
            do {
                try service.register()
            } catch {
                // 等待用户批准也会让 register() 抛错。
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

    /// 重新注册后不重发请求，用户可能已经切换模式。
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
            case .failed(let reason):
                completion(reason)
            case .unreachable(let reason):
                let why = reason ?? "no reply from the helper"
                // 先开始恢复，completion 里才能看到恢复正在进行。
                if self.service.status == .enabled, !self.isRegisteringAgain {
                    self.log.error("enabled helper is unreachable, registering it again: \(why, privacy: .public)")
                    self.registerAgain()
                }
                completion(why)
            }
        }
    }

    /// 退出前交还风扇。helper 没有回复时，等重新注册完成后才调用 done。
    func handBack(then done: @escaping @MainActor () -> Void) {
        guard !isRegisteringAgain else {
            waiters.append(done)
            return
        }
        guard isConnected else {
            done()
            return
        }
        send(.automatic, customRPM: 0) { [weak self] _ in
            guard let self, self.isRegisteringAgain else {
                done()
                return
            }
            self.waiters.append(done)
        }
    }

    private var isRegisteringAgain = false
    private var waiters: [@MainActor () -> Void] = []
    private var sent = 0

    private enum Outcome {
        case answered(String?)
        case failed(String)
        case unreachable(String?)
    }

    private final class Delivery {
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

    // launchd 找不到 helper 时可能只排队不报错。
    // 接管再交还 3 个风扇需要 6 次模式写入，另留 4 次写入的时间给排队。
    private static let replyTimeout = FanWriter.modeWriteRetry * 10

    private func deliver(_ mode: FanMode, customRPM: Double, done: @escaping @MainActor (Outcome) -> Void) {
        sent += 1
        let delivery = Delivery(done: done)
        guard let connection = makeConnection() else {
            delivery.finish(.unreachable("no connection to the helper"))
            return
        }
        // 旧请求的错误和超时不能断开新连接或触发重新注册。
        let id = ObjectIdentifier(connection)
        guard
            // XPC 在自己的队列回调，需要 @Sendable 避免继承 MainActor 隔离。
            let proxy = connection.remoteObjectProxyWithErrorHandler({ @Sendable [weak self] error in
                let reason = "connection failed: \(error.localizedDescription)"
                // 连接中断时 launchd 可按需重启 helper，无需重新注册。
                let isInvalid = (error as NSError).code == NSXPCConnectionInvalid
                Task { @MainActor in
                    let repairs = isInvalid && self?.isCurrent(id) == true
                    delivery.finish(repairs ? .unreachable(reason) : .failed(reason))
                }
            }) as? HelperProtocol
        else {
            delivery.finish(.unreachable("the connection has no helper proxy"))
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
            guard let self, self.isCurrent(id) else {
                delivery.finish(.failed("no reply before the connection closed"))
                return
            }
            self.dropConnection()
            delivery.finish(.unreachable(nil))
        }
    }

    private func isCurrent(_ id: ObjectIdentifier) -> Bool {
        connection.map(ObjectIdentifier.init) == id
    }

    // 移动、更新或重装应用后，launchd 可能仍沿用旧路径或旧 helper。
    func refreshRegistration(then done: @escaping @MainActor () -> Void) {
        let record = UserDefaults.standard.data(forKey: Self.registeredHelperKey)
        let isOutdated = service.status == .enabled && Self.helperFingerprint().map { $0 != record } == true
        // 空记录表示上次重新注册没做完，这时可能处于未注册状态。
        guard record?.isEmpty == true || isOutdated else {
            done()
            return
        }
        log.notice("the registered helper is not this app's, registering it again")
        registerAgain(then: done)
    }

    private static let registeredHelperKey = "registeredHelper"

    private static func helperFingerprint() -> Data? {
        let bundle = Bundle.main.bundleURL
        guard
            let plist = try? Data(
                contentsOf: bundle.appending(path: "Contents/Library/LaunchDaemons/\(HelperConstants.launchdPlistName)")
            ),
            let program = (try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])?[
                "BundleProgram"] as? String,
            let executable = try? Data(contentsOf: bundle.appending(path: program)),
            let fileID = try? bundle.appending(path: program).resourceValues(forKeys: [.fileIdentifierKey])
                .fileIdentifier
        else {
            log.fault("the app bundle has no readable helper plist, BundleProgram or executable")
            return nil
        }
        // 重装出内容相同的 helper 时，旧进程仍从废纸篓里的旧文件运行。清空废纸篓后，
        // App 无法验证它的签名，所以文件编号变了也要重新注册，让 launchd 换成新文件。
        let identity = withUnsafeBytes(of: fileID) { Data($0) }
        return Data(SHA256.hash(data: Data(bundle.path.utf8) + plist + executable + identity))
    }

    private func recordRegistration() {
        UserDefaults.standard.set(Self.helperFingerprint(), forKey: Self.registeredHelperKey)
    }

    private func registerAgain(then done: @escaping @MainActor () -> Void = {}) {
        waiters.append(done)
        dropConnection()
        isRegisteringAgain = true
        UserDefaults.standard.set(Data(), forKey: Self.registeredHelperKey)
        Task { @MainActor in
            await registerAndHandBack()
            dropConnection()
            isRegisteringAgain = false
            let finished = waiters
            waiters = []
            for waiter in finished { waiter() }
        }
    }

    private func registerAndHandBack() async {
        // 上次可能停在注销和注册之间，未注册时注销会报错。
        if service.status == .enabled || service.status == .requiresApproval {
            do {
                try await service.unregister()
            } catch {
                log.error("unregistering the helper failed: \(error.localizedDescription, privacy: .public)")
                return
            }
        }
        // macOS 27 保存注销状态前，重新注册会报 EPERM。频繁重试会延迟保存。
        var pauses: [Duration] = [.seconds(1), .seconds(2), .seconds(3), .seconds(5), .seconds(8), .seconds(13)]
        var attempt = 1
        while true {
            do {
                try service.register()
                break
            } catch {
                if service.status == .requiresApproval { break }
                guard !pauses.isEmpty else {
                    log.error("registering the helper again failed: \(error.localizedDescription, privacy: .public)")
                    return
                }
                attempt += 1
                try? await Task.sleep(for: pauses.removeFirst())
            }
        }
        if attempt > 1 { log.notice("helper registered again on attempt \(attempt)") }
        recordRegistration()
        log.notice("helper registered again, status \(String(describing: self.service.status), privacy: .public)")
        guard service.status == .enabled else { return }
        // 注册不会启动 helper。旧 helper 卡死时会被强制结束，来不及交还风扇，要靠新进程交还。
        await withCheckedContinuation { (finished: CheckedContinuation<Void, Never>) in
            deliver(.automatic, customRPM: 0) { [log] outcome in
                if case .answered(nil) = outcome {
                    log.notice("the new helper handed the fans back")
                } else {
                    log.error("the new helper did not confirm handing the fans back")
                }
                finished.resume()
            }
        }
    }

    func disconnect() {
        // 重新注册途中的连接用来确认风扇已交还，不能被同时失败的请求断开。
        guard !isRegisteringAgain else { return }
        dropConnection()
    }

    private func dropConnection() {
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

    // 请求自动模式，让 launchd 在 helper 退出后启动新进程交还风扇。
    private func helperExited(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        requestAutomatic(on: connection)
        onEnded?()
    }

    // 回复后没有别的请求复用这条连接就断开。失败时什么都不做，避免反复重新注册。
    private func requestAutomatic(on connection: NSXPCConnection) {
        let id = ObjectIdentifier(connection)
        let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in } as? HelperProtocol
        let sentBefore = sent
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in
                // 新模式可能已复用这条连接。
                guard let self, self.sent == sentBefore, let current = self.connection,
                    ObjectIdentifier(current) == id
                else { return }
                self.disconnect()
            }
        }
    }

    private func connectionEnded(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        self.connection = nil
        onEnded?()
    }
}
