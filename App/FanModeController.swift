import AppKit
import Observation
import ServiceManagement
import VaneCore

/// Talks to the privileged helper: registers it, asks for approval, sends modes.
@MainActor
@Observable
final class FanModeController {
    private(set) var mode = FanMode.automatic
    private(set) var modeChangedAt = Date.distantPast
    private(set) var errorMessage: String?

    @ObservationIgnored private var connection: NSXPCConnection?
    @ObservationIgnored private let service = SMAppService.daemon(plistName: HelperConstants.launchdPlistName)

    func select(_ newMode: FanMode) {
        guard newMode != mode else { return }
        errorMessage = nil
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
                    errorMessage = "无法安装后台组件：\(error.localizedDescription)"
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
            errorMessage = "后台组件不可用"
            return false
        }
    }

    private func askForApproval() {
        let alert = NSAlert()
        alert.messageText = "Vane 需要你的许可才能调节风扇"
        alert.informativeText = "在「系统设置」的「登录项与扩展」中允许 Vane 在后台运行。查看温度和转速不需要这一步。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "以后")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func send(_ newMode: FanMode) {
        guard
            let proxy = makeConnection()?.remoteObjectProxyWithErrorHandler({ [weak self] error in
                Task { @MainActor in self?.fail("无法连接后台组件：\(error.localizedDescription)") }
            }) as? HelperProtocol
        else { return }
        setMode(newMode)
        proxy.setMode(newMode.rawValue) { [weak self] error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.fail("风扇模式切换失败：\(error)")
                } else if newMode == .automatic {
                    self.connection?.invalidate()
                }
            }
        }
    }

    private func makeConnection() -> NSXPCConnection? {
        if let connection { return connection }
        guard let requirement = CodeSigning.requirement(for: HelperConstants.helperIdentifier) else {
            fail("这个构建没有开发者签名，不能控制风扇")
            return nil
        }
        let connection = NSXPCConnection(machServiceName: HelperConstants.machServiceName, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: HelperProtocol.self)
        connection.setCodeSigningRequirement(requirement)
        connection.invalidationHandler = { [weak self] in
            Task { @MainActor in self?.connectionEnded() }
        }
        connection.interruptionHandler = { [weak self] in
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
        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in } as? HelperProtocol
        proxy?.setMode(FanMode.automatic.rawValue) { [weak self] _ in
            Task { @MainActor in self?.connection?.invalidate() }
        }
        errorMessage = "后台组件意外退出，风扇已交还系统"
        setMode(.automatic)
    }

    private func connectionEnded() {
        connection = nil
        if mode != .automatic {
            fail("与后台组件的连接已断开，风扇已交还系统")
        }
    }

    private func fail(_ message: String) {
        errorMessage = message
        setMode(.automatic)
        connection?.invalidate()
    }

    private func setMode(_ newMode: FanMode) {
        mode = newMode
        modeChangedAt = .now
    }
}
