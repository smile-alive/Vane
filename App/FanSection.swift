import SwiftUI
import VaneCore

/// 单风扇时显示为宽卡片，多风扇时以两列网格排布。
struct FanSection: View {
    let fans: [Fan]

    var body: some View {
        switch fans.count {
        case 0:
            EmptyView()
        case 1:
            FanTile(fan: fans[0], title: "Fan", isWide: true)
        default:
            // 每行放两张卡片，`PanelView.width` 放不下三张带四位转速的卡片。
            // 奇数个风扇时最后一张卡片占满整行，避免留白。
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(fans.chunked(into: 2), id: \.first?.id) { row in
                    GridRow {
                        ForEach(row) { fan in
                            // 因 SMC 索引与物理风扇位置的对应关系未知，卡片按编号命名。
                            FanTile(fan: fan, title: "Fan \(fan.id + 1)", isWide: false)
                                .gridCellColumns(row.count == 1 ? 2 : 1)
                        }
                    }
                }
            }
        }
    }
}
