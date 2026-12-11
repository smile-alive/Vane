import SwiftUI

/// 从起始边起按可用宽度的 `fraction` 布局子视图，宽度不小于高度，让风扇在最低转速时仍显示圆点。
/// 遵循 `Animatable` 让 `fraction` 变化时滑动过渡而非跳变。SwiftUI 在从右到左布局中自动镜像。
struct LeadingFill: Layout {
    var fraction: Double

    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let width = max(bounds.height, bounds.width * fraction)
        for subview in subviews {
            subview.place(at: bounds.origin, proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}
