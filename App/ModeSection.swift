import SwiftUI
import VaneCore

/// The fan modes, styled like Control Center's Energy Mode.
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
                        EmptyView()
                    }
                    .buttonStyle(
                        ModeButtonStyle(
                            mode: mode,
                            isSelected: isSelected,
                            speed: mode == .custom && isSelected ? SpeedReading(modes: modes, drag: drag) : nil
                        )
                    )
                }
            }
            // Options expand inside the panel, as in Control Center, rather than in a menu off a toggle.
            if modes.mode == .custom {
                SpeedSlider(modes: modes, drag: drag)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }
}
