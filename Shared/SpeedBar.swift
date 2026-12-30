import SwiftUI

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
