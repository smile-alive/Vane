import SwiftUI

/// How fast a fan runs within its range, drawn like Control Center's volume and brightness bars:
/// a white fill on a grey track, which stays legible on glass where a tinted ProgressView washed out.
struct SpeedBar: View {
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(.fill.secondary)
            .overlay {
                LeadingFill(fraction: fraction) {
                    Capsule().fill(.white)
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : .smooth, value: fraction)
            .accessibilityElement()
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}
