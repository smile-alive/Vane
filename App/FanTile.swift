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
                // 省略图标，因为状态栏已有风扇图标，强调色圆圈看起来像开启的控制中心开关。
                Text(title).font(.caption).foregroundStyle(.secondary)
                speed
            }
            SpeedBar(fraction: fan.fraction)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panelCard()
        .accessibilityElement(children: .combine)
    }

    private var speed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Group {
                if let rpm = fan.rpm {
                    Text(rpm, format: .number.precision(.fractionLength(0)))
                } else {
                    Text(verbatim: "--")
                }
            }
            .font(.title2.weight(.semibold))
            .monospacedDigit()
            Text("rpm").font(.caption).foregroundStyle(.secondary)
        }
    }
}
