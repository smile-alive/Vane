import SwiftUI

/// The custom speed inside the selected custom button, following the thumb during a drag.
struct SpeedReading: View {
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
