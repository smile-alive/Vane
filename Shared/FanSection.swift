import SwiftUI
import VaneCore

struct FanSection: View {
    let fans: [Fan]

    var body: some View {
        switch fans.count {
        case 0:
            EmptyView()
        case 1:
            FanTile(fan: fans[0], title: "Fan", isWide: true)
        default:
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(fans.chunked(into: 2), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { fan in
                            // SMC 编号无法确定风扇的物理位置。
                            FanTile(fan: fan, title: "Fan \(fan.id + 1)", isWide: false)
                                .gridCellColumns(row.count == 1 ? 2 : 1)
                        }
                    }
                }
            }
        }
    }
}
