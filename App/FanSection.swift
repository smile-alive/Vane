import SwiftUI
import VaneCore

/// One fan gets a wide tile; more fans sit two per row.
struct FanSection: View {
    let fans: [Fan]

    var body: some View {
        switch fans.count {
        case 0:
            EmptyView()
        case 1:
            FanTile(fan: fans[0], title: "Fan", isWide: true)
        default:
            // Two tiles per row: at 300 pt a third tile no longer fits a four-digit speed.
            // An odd last tile spans the row rather than leaving a gap.
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(fans.chunked(into: 2), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { fan in
                            // Which SMC index is the left or right fan is unverified, so tiles are numbered.
                            FanTile(fan: fan, title: "Fan \(fan.id + 1)", isWide: false)
                                .gridCellColumns(row.count == 1 ? 2 : 1)
                        }
                    }
                }
            }
        }
    }
}

extension Array {
    /// Consecutive slices of `size` elements; the last may be shorter.
    func chunked(into size: Int) -> [ArraySlice<Element>] {
        precondition(size > 0, "chunks need at least one element")
        return stride(from: startIndex, to: endIndex, by: size).map { self[$0..<Swift.min($0 + size, endIndex)] }
    }
}

private struct FanTile: View {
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

/// How fast a fan runs within its range, drawn like Control Center's volume and brightness bars:
/// a white fill on a grey track, which stays legible on glass where a tinted ProgressView washed out.
private struct SpeedBar: View {
    let fraction: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule()
            .fill(.fill.secondary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(.white)
                        // At least as wide as tall, so a fan at its minimum still shows a dot.
                        .frame(width: max(proxy.size.height, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .animation(reduceMotion ? nil : .smooth, value: fraction)
            .accessibilityElement()
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}
