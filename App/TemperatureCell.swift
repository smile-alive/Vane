import SwiftUI

struct TemperatureCell: View {
    let celsius: Double?
    let label: LocalizedStringKey
    let unit: TemperatureUnit

    var body: some View {
        VStack(spacing: 2) {
            Text(verbatim: unit.format(celsius, hidesScale: true))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(celsius == nil ? Text("Unavailable") : Text(verbatim: unit.format(celsius)))
    }
}
