import SwiftUI

@Animatable
struct LeadingFill: Layout {
    var fraction: Double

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
