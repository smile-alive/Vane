import SwiftUI

/// 在单页中展示所有应用设置，风扇控制位于菜单栏面板。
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
                        // 具体单位直接显示 Foundation 提供的符号，例如 "°C"。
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
        // 分组样式的 Form 是滚动视图，其理想高度略小于内容高度，会显示滚动条。
        // 窗口采用该高度后能放下全部内容，因此禁用滚动。
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 460)
    }
}
