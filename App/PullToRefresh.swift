import SwiftUI

extension View {
    /// Refreshes when the list is pulled down at its top (A7).
    ///
    /// macOS has no such gesture of its own, and that of iOS loads while the list still moves, which would lose the reading position.
    /// - Parameter onMove: whether the list is being moved.
    func pullToRefresh(isRefreshing: Bool, onMove: @escaping (Bool) -> Void = { _ in }, action: @escaping () -> Void) -> some View {
        modifier(PullToRefresh(isRefreshing: isRefreshing, onMove: onMove, action: action))
    }
}

private struct PullToRefresh: ViewModifier {
    let isRefreshing: Bool
    let onMove: (Bool) -> Void
    let action: () -> Void
    /// Distance from the top; negative while the list is pulled beyond it.
    @State private var offset: CGFloat = 0
    @State private var isPulling = false
    @State private var isPulledFar = false
    #if os(macOS)
    /// macOS dampens the pull strongly: a swipe of about 280 points moves the list by 20.
    private static let distance: CGFloat = 20
    #else
    private static let distance: CGFloat = 80
    #endif

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, new in
                offset = new
                if isPulling, new <= -Self.distance { isPulledFar = true }
            }
            .onScrollPhaseChange { _, new in
                switch new {
                case .interacting:
                    // Only a pull that starts at the top counts, not arriving there with a quick scroll.
                    isPulling = offset <= 1 && !isRefreshing
                    isPulledFar = false
                case .idle:
                    let isDue = isPulledFar
                    (isPulling, isPulledFar) = (false, false)
                    // Only now that the list sprang back.
                    if isDue { action() }
                default:
                    // iOS springs back in a phase of its own; the pull still counts.
                    isPulling = false
                }
                onMove(new != .idle)
            }
            .onDisappear { onMove(false) }
            .overlay(alignment: .top) { indicator.padding(.top, 8) }
    }

    @ViewBuilder private var indicator: some View {
        if isRefreshing {
            ProgressView().controlSize(.small).padding(8).background(.regularMaterial, in: .circle)
        } else if (isPulling || isPulledFar) && offset < -3 {
            Image(systemName: "arrow.down").padding(8).background(.regularMaterial, in: .circle)
                .opacity(isPulledFar ? 1 : min(0.6, -offset / Self.distance))
                .accessibilityHidden(true)
        }
    }
}
