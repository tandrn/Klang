#if os(iOS)
import SwiftUI

@Animatable
struct PlayerCoverFlight: ViewModifier {
    let source: CGRect
    let target: CGRect
    var progress: CGFloat

    func body(content: Content) -> some View {
        let t = min(1, max(0, progress))
        let remaining = 1 - t
        let scale = t + remaining * source.width / target.width
        // Align horizontally early, while the vertical path stays tied to the drag.
        let x = target.midX + (source.midX - target.midX) * remaining * remaining
        let y = target.midY + (source.midY - target.midY) * remaining
        content
            .frame(width: target.width, height: target.width)
            .clipShape(.rect(cornerRadius: (6 + 6 * t) / scale))
            .scaleEffect(scale)
            .shadow(color: .black.opacity(0.18 * t), radius: 16 * t, y: 9 * t)
            .position(x: x, y: y)
    }
}
#endif
