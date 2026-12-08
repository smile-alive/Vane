import SwiftUI
import VaneCore

/// The menu bar panel: fans, temperatures, fan modes and app actions. Takes the readings as values,
/// so previews can show any number of fans without hardware.
struct PanelView: View {
    let snapshot: ThermalSnapshot
    let readsSensors: Bool
    let modes: FanModeController
    let openSettings: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if readsSensors {
                FanSection(fans: snapshot.fans)
                TemperatureRow(snapshot: snapshot)
                if !snapshot.fans.isEmpty {
                    ModeSection(modes: modes)
                }
            } else {
                Text("Can't read sensors")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            }
            // App actions go last, under a separator, as in the system's own panels (Wi-Fi, Bluetooth).
            Divider()
                .padding(.horizontal, 6)
            VStack(spacing: 0) {
                MenuRow(title: "Settings…", shortcut: ",", action: openSettings)
                MenuRow(title: "Quit", shortcut: "q") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
    }
}

/// A menu-item row: title, shortcut, and the accent highlight menus show under the pointer.
private struct MenuRow: View {
    let title: LocalizedStringKey
    let shortcut: Character
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "⌘\(String(shortcut).uppercased())")
                    .foregroundStyle(isHovered ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary))
            }
            .foregroundStyle(isHovered ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(isHovered ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(shortcut))
        .onHover { isHovered = $0 }
    }
}

#if DEBUG
    @MainActor
    private func previewPanel(fans count: Int) -> some View {
        let speeds: [Double] = [1488, 1483, 2210, 1975, 3020]
        let snapshot = ThermalSnapshot(
            fans: (0..<count).map {
                Fan(id: $0, rpm: speeds[$0], minimumRPM: 1000, maximumRPM: 3625, isSystemControlled: true)
            },
            cpu: 36, gpu: 35, auxiliary: .systemChip(33))
        let modes = FanModeController(helper: HelperConnection(), speedRange: { nil })
        return PanelView(snapshot: snapshot, readsSensors: true, modes: modes, openSettings: {})
            .background(GlassBackground())
    }

    #Preview("No fans") { previewPanel(fans: 0) }
    #Preview("1 fan") { previewPanel(fans: 1) }
    #Preview("2 fans") { previewPanel(fans: 2) }
    #Preview("3 fans") { previewPanel(fans: 3) }
    #Preview("5 fans") { previewPanel(fans: 5) }
#endif
