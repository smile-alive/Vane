import Observation
import ServiceManagement

@Observable
final class LoginItem {
    private(set) var isRegistered = SMAppService.mainApp.status == .enabled
    private(set) var errorMessage: String?

    /// 写入时注册或注销登录项，结果以系统状态为准。
    var isEnabled: Bool {
        get { isRegistered }
        set { setEnabled(newValue) }
    }

    private func setEnabled(_ enabled: Bool) {
        errorMessage = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            errorMessage = String(localized: "Couldn't change the login item: \(error.localizedDescription)")
        }
        if SMAppService.mainApp.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
        refresh()
    }

    func refresh() {
        isRegistered = SMAppService.mainApp.status == .enabled
    }
}
