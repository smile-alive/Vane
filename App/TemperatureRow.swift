import SwiftUI
import VaneCore

struct TemperatureRow: View {
    let snapshot: ThermalSnapshot

    @AppStorage(TemperatureUnit.storageKey) private var unit = TemperatureUnit.system

    var body: some View {
        HStack {
            TemperatureCell(celsius: snapshot.cpu, label: "CPU", unit: unit)
            TemperatureCell(celsius: snapshot.gpu, label: "GPU", unit: unit)
            switch snapshot.auxiliary {
            case .battery(let celsius): TemperatureCell(celsius: celsius, label: "Battery", unit: unit)
            case .systemChip(let celsius): TemperatureCell(celsius: celsius, label: "SoC", unit: unit)
            case nil: TemperatureCell(celsius: nil, label: "SoC", unit: unit)
            }
        }
        .padding(.vertical, 12)
        .panelCard()
    }
}
