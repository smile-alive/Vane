import SwiftUI
import VaneCore

struct ModeSection: View {
    let modes: FanModeController

    @State private var drag = SpeedDrag()

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fan Mode").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(FanMode.allCases, id: \.self) { mode in
                    let isSelected = modes.mode == mode
                    Button {
                        modes.select(mode)
                    } label: {
                        ModeLabel(
                            mode: mode,
                            speed: mode == .custom && isSelected ? SpeedReading(modes: modes, drag: drag) : nil)
                    }
                    .buttonStyle(ModeButtonStyle(isSelected: isSelected))
                }
            }
            if modes.mode == .custom {
                SpeedSlider(modes: modes, drag: drag)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelCard()
    }
}
