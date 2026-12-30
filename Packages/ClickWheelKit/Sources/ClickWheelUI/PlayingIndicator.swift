#if os(iOS)
import SwiftUI

struct PlayingIndicator: View {
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase

    @Environment(\.playbackMotionActive) private var motionActive

    var body: some View {
        let animated = motionActive && playing && !reduced && phase == .active
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !animated)) { tick in
            let time = tick.date.timeIntervalSinceReferenceDate
            HStack(spacing: 2) {
                ForEach(0..<5) { bar in
                    let i = Double(bar)
                    let wave = abs(sin(time * (5 + i) + i * 1.7))
                    Capsule().frame(width: 2, height: animated ? 4 + 13 * wave : playing ? 16 - abs(i - 2) * 5 : 4)
                }
            }
        }
        .frame(width: 20, height: 20)
        .animation(reduced ? nil : KlangMotion.feedback, value: playing)
        .accessibilityLabel(playing ? "Сейчас играет" : "На паузе")
    }
}

// The status layer never changes the width available to multiline labels.
struct SongThumbnail: View {
    let model: PrototypeModel
    let song: Track
    let side: CGFloat

    var body: some View {
        CoverView(track: song, root: model.library.root, small: true)
            .frame(width: side, height: side)
            .overlay {
                if model.playback.current?.id == song.id {
                    PlayingIndicator(playing: model.playback.playing)
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.black.opacity(0.52), in: .rect(cornerRadius: 6))
                        .transition(.opacity)
                }
            }
            .animation(KlangMotion.fade, value: model.playback.current?.id == song.id)
    }
}
#endif
