#if os(iOS)
import SwiftUI

struct PlayerCovers: View {
    let model: PrototypeModel
    let track: Track
    let queueIndex: Int?
    let swipe: CoverSwipe
    let source: CGRect
    let target: CGRect
    let progress: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let center = reduced ? 0 : swipe.page
        let shift = queueIndex == nil ? 0 : swipe.translation / (target.width + PlayerCoverFlight.gap)
        Strip(covers: self, center: center, lifted: reduced || model.playback.playing,
              position: CGFloat(center) - min(1, max(-1, shift)))
            .animation(reduced ? nil : KlangMotion.track, value: swipe.page)
    }

    private func song(at step: Int) -> Track? {
        guard step != 0 else { return track }
        return model.queue.adjacent(to: queueIndex, step: step).flatMap { model.lookup[$0] }
    }

    // Keep three slots around the *displayed* position. A second skip can
    // retarget the spring before the first cover has finished leaving.
    @Animatable fileprivate struct Strip: View {
        let covers: PlayerCovers
        let center: Int
        let lifted: Bool
        var position: CGFloat

        var body: some View {
            let nearest = Int(position.rounded())
            let radius = covers.queueIndex == nil ? 0 : 1
            ZStack {
                ForEach((nearest - radius)...(nearest + radius), id: \.self) { index in
                    if let track = covers.song(at: index - center) {
                        ZStack {
                            CoverView(track: track, root: covers.model.library.root)
                                .id(track.id)
                                .transition(.opacity)
                        }
                        .animation(KlangMotion.fade, value: track.id)
                        .modifier(PlayerCoverFlight(source: covers.source, target: covers.target, progress: covers.progress,
                                                    lift: lifted ? 1 : 0, pageOffset: CGFloat(index) - position))
                        .animation(covers.reduced ? nil : KlangMotion.playback, value: lifted)
                        .transition(.identity)
                    }
                }
            }
        }
    }
}
#endif
