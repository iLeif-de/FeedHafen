import SocialCore
import SwiftUI

/// Shows pictures whole, side by side where they fit. Used for reading and writing, so both look the same.
struct PictureRows: Layout {
    let ratios: [Double?]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width.map { $0.isFinite ? $0 : 480 } ?? 480
        return CGSize(width: width, height: PictureLayout(ratios, width: width).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, PictureLayout(ratios, width: bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }
}
