#if os(iOS)
import SwiftUI

struct CatalogSongRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let model: PrototypeModel
    let source: CollectionFilter
    let song: Track
    let index: Int
    let artwork: Bool

    private var subtitle: String {
        if case .artist = source { return song.albumTitle }
        return song.artist
    }

    var body: some View {
        HStack(spacing: 10) {
            Button { model.playCollection(source, startingAt: song.id) } label: {
                HStack(spacing: 12) {
                    if artwork {
                        SongThumbnail(model: model, song: song, side: 48)
                    } else if model.playback.current?.id == song.id {
                        PlayingIndicator(playing: model.playback.playing)
                            .transition(.opacity)
                    } else {
                        Text(String(song.trackNumber ?? (index + 1))).monospacedDigit().foregroundStyle(.secondary)
                            .frame(minWidth: 20)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(song.title).font(.body.weight(.medium))
                        Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Text(String(format: "%d:%02d", Int(song.duration) / 60, Int(song.duration) % 60))
                        .monospacedDigit().font(.caption).foregroundStyle(.secondary).fixedSize()
                }.frame(minHeight: 56).padding(.vertical, 4).contentShape(Rectangle())
                .animation(reduced ? KlangMotion.fade : KlangMotion.content, value: model.playback.current?.id == song.id)
            }.accessibilityIdentifier("catalogSong-\(index)")
            Button { model.present(.track(song.id)) } label: {
                Image(systemName: "ellipsis").frame(width: 44, height: 44)
            }.accessibilityLabel("Действия с песней")
        }
        .padding(.leading, 18).padding(.trailing, 8).buttonStyle(.plain)
        if case .playlist = source {
            EmptyView()
        } else {
            Divider().padding(.leading, artwork ? 78 : 50)
        }
    }
}
#endif
