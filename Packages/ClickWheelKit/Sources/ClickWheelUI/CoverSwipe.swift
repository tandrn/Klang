#if os(iOS)
import SwiftUI
import ClickWheelCore

@MainActor @Observable
final class CoverSwipe {
    // A page identifies a position, not a song. In a two-song queue the same
    // artwork must be able to enter from either side without crossing the center.
    private(set) var page = 0
    var translation: CGFloat = 0

    nonisolated static func action(distance: CGFloat, projected: CGFloat, width: CGFloat) -> WheelAction? {
        guard width > 0, abs(distance) > 18, distance * projected > 0 else { return nil }
        let threshold = min(90, max(48, width * 0.24))
        guard abs(distance) >= threshold || abs(projected) >= threshold * 1.5 else { return nil }
        return distance < 0 ? .next : .previous
    }

    func turn(_ action: WheelAction, in model: PrototypeModel) {
        let previous = model.playback.current?.id
        model.apply(action)
        if model.playback.current?.id != previous {
            // Rebase the drag in the same transaction as the queue change.
            translation = 0
            page += action == .next ? 1 : -1
        }
    }

    func settle() {
        guard translation != 0 else { return }
        withAnimation(KlangMotion.track) { translation = 0 }
    }
}
#endif
