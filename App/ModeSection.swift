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

/// Shown under the mode buttons while the custom mode runs; the custom button shows its value. The value
/// follows the thumb as it moves; the helper gets it when the drag ends, so a drag sends one speed rather
/// than dozens.
private struct SpeedSlider: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // No `step:`: on macOS it draws a mark under every step, and the slider shows no marks.
        Slider(
            value: Binding(get: { drag.value ?? modes.customSpeed }, set: { drag.value = $0 }),
            in: 0...1
        ) {
            Text("Fan Speed")
        } onEditingChanged: { editing in
            guard !editing, drag.value != nil else { return }
            // Read the step here, not in `body`: the slider keeps the closure from when the drag began, so a
            // value captured then would save the starting speed and snap the thumb back.
            modes.setCustomSpeed(drag.step(saved: modes.customSpeed))
            drag.value = nil
        }
        .labelsHidden()
        .accessibilityValue(Text(drag.step(saved: modes.customSpeed), format: .percent.precision(.fractionLength(0))))
    }
}

/// The slider's value while a drag is in progress, nil otherwise. Shared by the slider and the custom
/// button; as an observable object, only those two redraw on each move, not the whole section.
@MainActor @Observable
private final class SpeedDrag {
    var value: Double?

    /// The nearest 5% step. Only the shown and saved speed snap: snapping the thumb mid-drag fights the
    /// pointer and makes the value flicker between neighbouring steps.
    func step(saved: Double) -> Double { ((value ?? saved) * 20).rounded() / 20 }
}

/// The custom speed inside the selected custom button, following the thumb during a drag.
private struct SpeedReading: View {
    let modes: FanModeController
    let drag: SpeedDrag

    var body: some View {
        // A smaller sign keeps "100%" inside the 44 pt circle with room around it. The sign trails the number
        // in both supported languages.
        let percent = Int((drag.step(saved: modes.customSpeed) * 100).rounded())
        Text("\(Text(percent, format: .number))\(Text(verbatim: "%").font(.system(size: 8, weight: .semibold)))")
            .font(.system(size: 13, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
            // The slider's drag runs in an animation, and the text inherits it: for a frame the old and
            // new text are both laid out and the number slides sideways. Swap the text without animating.
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
    }
}

/// A round glyph over a caption, dimmed while pressed like Control Center's buttons. The selected custom
/// button shows its speed in place of the glyph.
private struct ModeButtonStyle: ButtonStyle {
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
