#if os(iOS)
import SwiftUI
import ClickWheelCore

struct ItemDetailView: View {
    let model: PrototypeModel
    let track: Track
    @Environment(\.dynamicTypeSize) private var size

    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if !size.isAccessibilitySize {
                    CoverView(track: track, root: model.library.root)
                        .containerRelativeFrame(.horizontal) { width, _ in min(133, width * 0.29) }
                        .id(track.id)
                        .transition(.opacity)
                        .animation(reduced ? nil : .easeOut(duration: 0.2), value: track.id)
                        .shadow(color: .black.opacity(0.20), radius: 8, y: 5)
                }
                VStack(alignment: .leading, spacing: 4) {
                    MarqueeText(track.title).font(.title3.bold())
                        .accessibilityIdentifier("trackTitle")
                    MarqueeText(track.artist).font(.body).lineLimit(1)
                    if !track.album.isEmpty && !size.isAccessibilitySize {
                        MarqueeText(track.album).font(.subheadline).foregroundStyle(.primary.opacity(0.72)).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Button { model.perform(.favorite(track.id)) } label: {
                    Image(systemName: model.settings.favorites.contains(track.id) ? "heart.fill" : "heart")
                        .symbolEffect(.bounce, value: !reduced && model.settings.favorites.contains(track.id))
                        .foregroundStyle(model.settings.favorites.contains(track.id) ? Color.pink : .primary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.settings.favorites.contains(track.id) ? "Убрать из избранного" : "В избранное")
                .accessibilityIdentifier("favorite")
            }
            .frame(maxHeight: .infinity)
            Playhead(playback: model.playback)
            HStack(spacing: 8) {
                Button { model.perform(.shuffle) } label: {
                    Image(systemName: "shuffle").frame(width: 30, height: 30)
                        .foregroundStyle(model.settings.shuffle ? Color.blue : .primary)
                }.accessibilityLabel("Перемешать").accessibilityValue(model.settings.shuffle ? "Вкл." : "Выкл.")
                    .accessibilityIdentifier("shuffle")
                Spacer(minLength: 0)
                transport("Предыдущий", "backward.end.fill", .previous)
                transport(model.playback.playing ? "Пауза" : "Воспроизвести",
                          model.playback.playing ? "pause.fill" : "play.fill", .playPause)
                    .accessibilityIdentifier("toggle")
                transport("Следующий", "forward.end.fill", .next)
                Spacer(minLength: 0)
                Button { model.perform(.loop) } label: {
                    Image(systemName: model.settings.loop == .one ? "repeat.1" : "repeat")
                        .frame(width: 30, height: 30)
                        .foregroundStyle(model.settings.loop == .off ? Color.primary : .blue)
                }.accessibilityLabel("Повтор").accessibilityValue(model.settings.loop.rawValue)
                    .accessibilityIdentifier("repeat")
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private func transport(_ title: String, _ symbol: String, _ action: ClickWheelCore.WheelAction) -> some View {
        Button { model.apply(action) } label: {
            Image(systemName: symbol).frame(width: 32, height: 32)
        }
        .accessibilityLabel(title)
    }
}
#endif
