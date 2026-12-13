import SwiftUI

struct SettingsView: View {
    let loginItem: LoginItem

    @AppStorage(TemperatureUnit.storageKey) private var unit = TemperatureUnit.system

    var body: some View {
        Form {
            Section {
                Toggle(
                    "Open at Login",
                    isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.setEnabled($0) })
                )
            } footer: {
                if let error = loginItem.errorMessage {
                    Text(error).foregroundStyle(.secondary)
                }
            }
            Section {
                Picker("Temperature Unit", selection: $unit) {
                    ForEach(TemperatureUnit.allCases, id: \.self) { unit in
                        Group {
                            if unit == .system {
                                Text("System Setting")
                            } else {
                                Text(verbatim: unit.unit.symbol)
                            }
                        }
                        .tag(unit)
                    }
                }
            }
        }
        .formStyle(.grouped)
        // 分组 Form 会低估内容高度，即使窗口能放下全部内容也会显示滚动条。
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 460)
    }
}
