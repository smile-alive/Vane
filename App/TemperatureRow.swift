import SwiftUI
import VaneCore

struct TemperatureRow: View {
    let snapshot: ThermalSnapshot

    @AppStorage(TemperatureUnit.storageKey) private var unit = TemperatureUnit.system

    var body: some View {
        HStack {
            cell(snapshot.cpu, label: "CPU")
            cell(snapshot.gpu, label: "GPU")
            switch snapshot.auxiliary {
            case .battery(let celsius): cell(celsius, label: "Battery")
            case .systemChip(let celsius): cell(celsius, label: "SoC")
            case nil: cell(nil, label: "SoC")
            }
        }
        .padding(.vertical, 12)
        .panelCard()
    }

    private func cell(_ celsius: Double?, label: LocalizedStringKey) -> some View {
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
