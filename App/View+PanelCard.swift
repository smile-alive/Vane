import SwiftUI

extension View {
    /// 面板中各分区卡片共用的底色和圆角，内边距由各卡片按内容自行决定。
    func panelCard() -> some View {
        background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }
}
