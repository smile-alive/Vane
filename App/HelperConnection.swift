import CryptoKit
import Foundation
import ServiceManagement
import VaneCore
import os

/// 管理特权 helper 的应用端逻辑，包括 `SMAppService` 注册与 XPC 连接。仅转发风扇模式，不维护模式状态。
@MainActor
final class HelperConnection {
    enum Status {
        case enabled
        case needsApproval
        case unavailable
    }

    /// XPC 连接断开时调用。客户端断开后 helper 会将风扇控制权交还 macOS，任何活跃模式随之结束。
    var onEnded: (() -> Void)?

    private var connection: NSXPCConnection?
    private static let log = Logger(subsystem: HelperConstants.appIdentifier, category: "helper-connection")
    private var log: Logger { Self.log }
    private let service = SMAppService.daemon(plistName: HelperConstants.launchdPlistName)

    var isConnected: Bool { connection != nil }

    /// 无副作用地检查 helper 是否已启用，供启动时恢复模式而不触发授权提示。
    var isEnabled: Bool { service.status == .enabled }

    /// 按需注册 helper 并返回其是否可接收模式指令。
    func prepare() -> Status {
        if service.status == .notRegistered || service.status == .notFound {
            do {
                try service.register()
            } catch {
                // 需要用户批准时 register() 也会抛错，通过 status 区分具体原因。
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

    /// 向 helper 发送风扇模式，`mode` 为 `.custom` 时附带 `customRPM`。成功时向 `completion` 传入 `nil`，失败时传入错误信息。
    ///
    /// 若已启用的 helper 未响应，本方法会重新注册并使本次请求失败，面板切回自动模式供用户重选。
    /// 用户移动或删除注册过 helper 的应用包时会触发此情况。系统仍保留启用状态，但 launchd 找不到可执行文件，消息会一直等待。
    /// 修复注册后不重发原模式，因为期间用户可能已切换其他模式。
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
                completion(why)
                guard self.service.status == .enabled, !self.isRegisteringAgain else { return }
                self.log.error("enabled helper is unreachable, registering it again: \(why, privacy: .public)")
                self.registerAgain()
            }
        }
    }

    private var isRegisteringAgain = false
    /// 记录已发送的消息数，供迟到的回复判断是否已有后续消息发出。
    private var sent = 0

    private enum Outcome {
        /// helper 已回复，成功时为 `nil`，失败时为拒绝原因。
        case answered(String?)
        case failed(String)
        case unreachable(String?)
    }

    /// 保证单条消息只回调一次，取回复、错误或超时中最先到达的结果。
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

    /// 判定无响应消息为 helper 丢失前的等待时长。launchd 对无法拉起的 helper 只排队不报错，超时是唯一信号。
    /// 固件拒绝写入时，正常 helper 也会耗时较长：每次模式写入最多重试 `FanWriter.modeWriteRetry`，
    /// 被拒的模式在三风扇 Mac Pro 上要接管 3 次、交还 3 次，共 6 次。留到 10 次，覆盖前一条命令排队的时间。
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
            self.disconnect()
            delivery.finish(.unreachable(nil))
        }
    }

    private func isCurrent(_ id: ObjectIdentifier) -> Bool {
        connection.map(ObjectIdentifier.init) == id
    }

    // 移动或更新应用后，launchd 可能仍沿用旧路径或旧 helper。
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

    /// 计算当前应用路径、launchd plist 与 helper 可执行文件的 SHA-256 指纹。
    /// 可执行文件的位置取自 plist 的 `BundleProgram`，与 launchd 实际启动的文件保持一致。
    private static func helperFingerprint() -> Data? {
        let bundle = Bundle.main.bundleURL
        guard
            let plist = try? Data(
                contentsOf: bundle.appending(path: "Contents/Library/LaunchDaemons/\(HelperConstants.launchdPlistName)")
            ),
            let program = (try? PropertyListSerialization.propertyList(from: plist, format: nil) as? [String: Any])?[
                "BundleProgram"] as? String,
            let executable = try? Data(contentsOf: bundle.appending(path: program))
        else {
            log.fault("the app bundle has no readable helper plist, BundleProgram or executable")
            return nil
        }
        return Data(SHA256.hash(data: Data(bundle.path.utf8) + plist + executable))
    }

    private func recordRegistration() {
        UserDefaults.standard.set(Self.helperFingerprint(), forKey: Self.registeredHelperKey)
    }

    /// 将 helper 注册替换为指向当前应用包。替换期间发出的模式请求立即失败，避免发往正在替换的旧注册。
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
            // unregister() 刚返回时，Background Task Management 仍向 register() 报告该项已启用，
            // 导致 register() 跳过处理并在禁用生效后报 EPERM。需等 Background Task Management 保存存储后
            // 才会显示为禁用，耗时数秒且频繁请求会更慢。按递增间隔重试共 32 秒，超过 macOS 27 上观察到的延迟。
            var pauses: [Duration] = [.seconds(1), .seconds(2), .seconds(3), .seconds(5), .seconds(8), .seconds(13)]
            var attempt = 1
            while true {
                do {
                    try service.register()
                    break
                } catch {
                    // 新注册需要用户批准时 register() 也会抛错。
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

    /// 立即清空并作废当前连接，让下次模式请求建立新连接，不复用正在关闭的连接。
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
        // 捕获连接标识，防止旧连接或已断开连接的回调影响当前连接。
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

    /// 处理 helper 意外退出，避免它继续占用风扇控制权。launchd 不会在所有退出场景下重启 helper，
    /// 因此发送自动模式请求拉起新实例，新实例启动时恢复固件控制并切回自动模式。
    private func helperExited(_ id: ObjectIdentifier) {
        guard let connection, ObjectIdentifier(connection) == id else { return }
        let proxy = connection.remoteObjectProxyWithErrorHandler { @Sendable _ in } as? HelperProtocol
        let sentBefore = sent
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in
                // 崩溃后选择的新模式已通过此连接发出，此时断开会中断该模式。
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
