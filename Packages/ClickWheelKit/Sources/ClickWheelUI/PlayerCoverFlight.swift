#if os(iOS)
import SwiftUI

@Animatable
struct PlayerCoverFlight: ViewModifier {
    let source: CGRect
    let target: CGRect
    var progress: CGFloat
    var lift: CGFloat
    let pageOffset: CGFloat

    static let gap: CGFloat = 22

    func body(content: Content) -> some View {
        let t = min(1, max(0, progress))
        let remaining = 1 - t
        let distance = min(1, abs(pageOffset))
        // Pause affects only the expanded artwork. Keep both the mini-player
        // endpoint and the touch target fixed, even mid-gesture.
        let expanded = 0.91 + 0.09 * lift
        let scale = (t * expanded + remaining * source.width / target.width) * (1 - 0.055 * distance)
        // Align horizontally early, while the vertical path stays tied to the drag.
        let x = target.midX + (source.midX - target.midX) * remaining * remaining
        let y = target.midY + (source.midY - target.midY) * remaining
        content
            .frame(width: target.width, height: target.width)
            .clipShape(.rect(cornerRadius: (6 + 6 * t) / scale))
            .scaleEffect(scale)
            .shadow(color: .black.opacity((0.09 + 0.12 * lift) * t), radius: (6 + 10 * lift) * t, y: (3 + 7 * lift) * t)
            .offset(x: pageOffset * (target.width + Self.gap))
            .opacity(min(1, (1 - distance) * 8))
            // Keep the edges of a sliding cover clear of the landscape controls.
            .frame(width: target.width + 64, height: target.height + 112)
            .clipped()
            .position(x: x, y: y)
    }
}
#endif
