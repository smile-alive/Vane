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
