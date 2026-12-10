import SwiftUI
import VaneCore

/// A round glyph over a caption, dimmed while pressed like Control Center's buttons. The selected custom
/// button shows its speed in place of the glyph.
struct ModeButtonStyle: ButtonStyle {
    let mode: FanMode
    let isSelected: Bool
    let speed: SpeedReading?

    func makeBody(configuration: Configuration) -> some View {
        // Three buttons share 252 pt, 84 pt each: a 44 pt circle, as in Control Center's modules, leaves
        // room for the longest label ("Full Speed") on one line.
        VStack(spacing: 6) {
            glyph
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 44, height: 44)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary), in: .circle
                )
                .opacity(configuration.isPressed ? 0.6 : 1)
            Text(title).font(.caption).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder private var glyph: some View {
        if let speed {
            speed
        } else {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium))
        }
    }

    private var title: LocalizedStringKey {
        switch mode {
        case .automatic: "Automatic"
        case .full: "Full Speed"
        case .custom: "Custom"
        }
    }

    private var symbol: String {
        switch mode {
        case .automatic: "a.circle"
        case .full: "wind"
        case .custom: "slider.horizontal.3"
        }
    }
}
