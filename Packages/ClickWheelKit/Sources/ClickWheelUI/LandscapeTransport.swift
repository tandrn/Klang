#if os(iOS)
import SwiftUI

struct LandscapeTransport: View {
    let model: PrototypeModel
    let track: Track
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                VStack(spacing: 8) {
                    CoverView(track: track, root: model.library.root)
                        .shadow(color: .black.opacity(0.18), radius: 9, y: 5)
                    VStack(spacing: 2) {
                        MarqueeText(track.title).font(.headline)
                        MarqueeText(track.artist).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .id(track.id)
                .transition(.opacity)
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.32), value: track.id)
            Playhead(playback: model.playback)
            HStack(spacing: 24) {
                Button { model.apply(.previous) } label: {
                    Image(systemName: "backward.end.fill").frame(width: 32, height: 32)
                }.accessibilityLabel("Предыдущий")
                    .accessibilityIdentifier("landscapePrevious")
                Button { model.apply(.playPause) } label: {
                    Image(systemName: model.playback.playing ? "pause.fill" : "play.fill").frame(width: 32, height: 32)
                }.accessibilityLabel(model.playback.playing ? "Пауза" : "Воспроизвести")
                    .accessibilityIdentifier("landscapeToggle")
                Button { model.apply(.next) } label: {
                    Image(systemName: "forward.end.fill").frame(width: 32, height: 32)
                }.accessibilityLabel("Следующий")
                    .accessibilityIdentifier("landscapeNext")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 10)
    }
}
#endif
