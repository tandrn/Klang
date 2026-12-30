#if os(iOS)
import SwiftUI

/// Reveal the full-size backdrop without resizing or remeasuring its artwork.
@Animatable
struct PlayerOutline: Shape {
    let bar: CGRect
    var progress: CGFloat

    func path(in rect: CGRect) -> Path {
        let remaining = min(1, max(0, 1 - progress))
        // Clear the tab bar before the playback controls appear. The top edge
        // continues to follow the finger for the entire gesture.
        let inset = max(0, 1 - progress * 4)
        let top = rect.minY + (bar.minY - rect.minY) * remaining
        let bottom = rect.maxY + (bar.maxY - rect.maxY) * inset * inset
        let bounds = CGRect(
            x: rect.minX + (bar.minX - rect.minX) * remaining * remaining,
            y: top,
            width: rect.width + (bar.width - rect.width) * remaining * remaining,
            height: bottom - top
        )
        return RoundedRectangle(cornerRadius: 24 * min(1, remaining * 5)).path(in: bounds)
    }
}
#endif
