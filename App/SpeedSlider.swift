import SwiftUI

/// Shown under the mode buttons while the custom mode runs; the custom button shows its value. The value
/// follows the thumb as it moves; the helper gets it when the drag ends, so a drag sends one speed rather
/// than dozens.
struct SpeedSlider: View {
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
