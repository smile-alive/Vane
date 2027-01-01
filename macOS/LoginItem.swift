import Observation
import ServiceManagement

@Observable
final class LoginItem {
    private(set) var isRegistered = SMAppService.mainApp.status == .enabled
    private(set) var errorMessage: String?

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
