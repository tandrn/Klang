#if os(iOS)
import SwiftUI

extension EnvironmentValues {
    @Entry var playbackMotionActive = true
}

enum KlangMotion {
    // A long track can take several frames to travel one physical pixel.
    // Short clips can use the full refresh rate negotiated by the scene.
    static func playheadInterval(duration: Double, pixels: CGFloat, reduced: Bool) -> TimeInterval {
        guard !reduced, duration > 0, pixels > 0 else { return 0.25 }
        return min(0.25, duration / pixels)
    }

    static let lyrics = Animation.easeInOut(duration: 0.32)
    static let lyricsReveal: ClosedRange<CGFloat> = 0.46...1
    static let feedback = Animation.smooth(duration: 0.26)
    static let content = Animation.easeInOut(duration: 0.3)
    static let panel = Animation.smooth(duration: 0.4)
    static let player = Animation.spring(duration: 0.48, bounce: 0)
    static let track = Animation.spring(duration: 0.36, bounce: 0)
    static let playback = Animation.spring(duration: 0.42, bounce: 0)
    static let press = Animation.smooth(duration: 0.16)
    static let scrub = Animation.spring(duration: 0.24, bounce: 0)
    static let fade = Animation.easeInOut(duration: 0.18)
}

extension AnyTransition {
    // The player and transcript share a background. Stagger foregrounds in
    // both directions so the two sets of titles and buttons don't stack.
    @MainActor static func lyricsEntrance(reduced: Bool) -> AnyTransition {
        let reveal = AnyTransition.modifier(
            active: FlightOpacity(progress: 0, range: KlangMotion.lyricsReveal),
            identity: FlightOpacity(progress: 1, range: KlangMotion.lyricsReveal)
        )
        return .asymmetric(insertion: reduced ? reveal : reveal.combined(with: .offset(y: 12)), removal: .opacity)
    }

    // Remove the previous lettering before the new title becomes legible.
    @MainActor static let trackLabel = AnyTransition.modifier(
        active: FlightOpacity(progress: 0, range: 0.5...1),
        identity: FlightOpacity(progress: 1, range: 0.5...1)
    )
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
