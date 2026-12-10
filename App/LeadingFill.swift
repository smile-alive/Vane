import SwiftUI

/// Sizes its content to `fraction` of the offered width from the leading edge, at least as wide as tall so
/// a fan at its minimum still shows a dot. Animatable, so a changing fraction slides rather than jumps.
/// SwiftUI mirrors the placement in right-to-left layouts.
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
