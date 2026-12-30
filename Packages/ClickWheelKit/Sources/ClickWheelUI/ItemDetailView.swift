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
                        .animation(KlangMotion.content, value: track.id)
                        .shadow(color: .black.opacity(0.20), radius: 8, y: 5)
                }
                ViewThatFits(in: .vertical) {
                    if model.settings.compactTitles != true {
                        metadata(wrap: true).fixedSize(horizontal: false, vertical: true)
                    }
                    metadata(wrap: false)
                }
                .id(track.id).transition(.opacity)
                .animation(KlangMotion.content, value: track.id)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: .infinity)
            Playhead(playback: model.playback)
            HStack(spacing: 8) {
                Button { model.perform(.shuffle) } label: {
                    Image(systemName: "shuffle").frame(width: 30, height: 30)
                        .foregroundStyle(model.settings.shuffle ? Color.primary : .secondary)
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
                        .foregroundStyle(model.settings.loop == .off ? Color.secondary : .primary)
                }.accessibilityLabel("Повтор").accessibilityValue(model.settings.loop.rawValue)
                    .accessibilityIdentifier("repeat")
            }
            .buttonStyle(.glass)
            .animation(KlangMotion.feedback, value: model.settings.shuffle)
            .animation(KlangMotion.feedback, value: model.settings.loop)
            .buttonBorderShape(.circle)
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 16)
    }

    private func metadata(wrap: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            label(track.title, wrap: wrap).font(.title3.bold())
                .accessibilityIdentifier("trackTitle")
            label(track.artist, wrap: wrap).font(.body)
            if !track.album.isEmpty && !size.isAccessibilitySize {
                label(track.album, wrap: wrap).font(.subheadline).foregroundStyle(.primary.opacity(0.72))
            }
        }
    }

    @ViewBuilder
    private func label(_ text: String, wrap: Bool) -> some View {
        if wrap {
            Text(text).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
        } else {
            MarqueeText(text)
        }
    }

    private func transport(_ title: String, _ symbol: String, _ action: ClickWheelCore.WheelAction) -> some View {
        Button { model.apply(action) } label: {
            Image(systemName: symbol)
                .contentTransition(reduced ? .opacity : .symbolEffect(.replace))
                .animation(KlangMotion.feedback, value: symbol).frame(width: 32, height: 32)
        }
        .accessibilityLabel(title)
    }
}
#endif
