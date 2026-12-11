import SwiftUI
import VaneCore

/// 展示 CPU、GPU 以及第三项温度，笔记本为电池，台式机为 SoC 芯片。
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
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }

    private func cell(_ celsius: Double?, label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: unit.format(celsius, hidesScale: true))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        // VoiceOver 先朗读标签，缺失读数时朗读「不可用」而非破折号。
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(celsius == nil ? Text("Unavailable") : Text(verbatim: unit.format(celsius)))
    }
}
