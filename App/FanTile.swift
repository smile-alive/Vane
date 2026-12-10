import SwiftUI
import VaneCore

struct FanTile: View {
    let fan: Fan
    let title: LocalizedStringKey
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isWide {
                HStack {
                    Text(title).font(.callout)
                    Spacer()
                    speed
                }
            } else {
                // No glyph: the status item above already shows a fan, and an accent circle reads as
                // a Control Center toggle that is on, which these tiles are not.
                Text(title).font(.caption).foregroundStyle(.secondary)
                speed
            }
            SpeedBar(fraction: fan.fraction)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var speed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(fan.rpm, format: .number.precision(.fractionLength(0)))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text("rpm").font(.caption).foregroundStyle(.secondary)
        }
    }
}
