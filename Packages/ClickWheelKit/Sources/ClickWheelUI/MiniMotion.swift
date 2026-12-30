#if os(iOS)
import SwiftUI

/// Only the selected tab supplies the resting frames, in window coordinates.
@MainActor @Observable
final class MiniMotion {
    var bar = CGRect.zero
    var cover = CGRect.zero
    private var interactiveProgress: CGFloat?

    func progress(expanded: Bool) -> CGFloat {
        interactiveProgress ?? (expanded ? 1 : 0)
    }

    func drag(up distance: CGFloat, expanded: Bool) {
        guard bar.minY > 0 else { return }
        let origin: CGFloat = expanded ? 1 : 0
        interactiveProgress = min(1, max(0, origin + distance / bar.minY))
    }

    func settle() {
        guard interactiveProgress != nil else { return }
        withAnimation(KlangMotion.player) { interactiveProgress = nil }
    }
}
#endif
