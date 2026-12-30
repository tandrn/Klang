#if os(iOS)
import SwiftUI

extension EnvironmentValues {
    @Entry var playbackMotionActive = true
}

enum KlangMotion {
    static let lyrics = Animation.easeInOut(duration: 0.32)
    static let feedback = Animation.smooth(duration: 0.26)
    static let content = Animation.easeInOut(duration: 0.3)
    static let panel = Animation.smooth(duration: 0.4)
    static let player = Animation.spring(duration: 0.48, bounce: 0)
    static let fade = Animation.easeInOut(duration: 0.18)
}

// Interpolate the progress itself. A Boolean opacity target would dissolve
// the moving cover for the entire flight instead of only at the handoff.
struct FlightOpacity: ViewModifier, Animatable {
    nonisolated var progress: CGFloat
    let range: ClosedRange<CGFloat>

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let t = (progress - range.lowerBound) / (range.upperBound - range.lowerBound)
        content.opacity(min(1, max(0, t)))
    }
}
#endif
