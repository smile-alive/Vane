import SwiftUI

/// The Settings window's content: one page, since there are only a few settings. Fan control lives in the panel.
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
                    Text("System Setting").tag(TemperatureUnit.system)
                    Text(verbatim: "°C").tag(TemperatureUnit.celsius)
                    Text(verbatim: "°F").tag(TemperatureUnit.fahrenheit)
                }
            }
        }
        .formStyle(.grouped)
        // A grouped Form is a scroll view, and its ideal height comes out a little short of its content,
        // so it shows a scroller. Everything fits once the window takes that height, so turn scrolling off.
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 460)
    }
}
