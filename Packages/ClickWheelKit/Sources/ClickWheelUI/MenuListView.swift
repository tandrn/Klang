#if os(iOS)
import SwiftUI

struct MenuListView: View {
    let model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(model.tracks.enumerated(), id: \.element.id) { index, track in
                        Button { model.open(index) } label: {
                            MenuRowView(track: track, root: model.library.root,
                                        selected: index == model.state.selection,
                                        playing: model.playback.playing && model.playback.current?.id == track.id,
                                        favorite: model.settings.favorites.contains(track.id))
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if let current = model.playback.current, current.id != track.id {
                                Button("Играть следующей", systemImage: "text.insert") { model.perform(.playNext(track.id)) }
                            }
                            Button("Действия с песней", systemImage: "ellipsis.circle") { model.present(.track(track.id)) }
                            Button(model.settings.favorites.contains(track.id) ? "Убрать из избранного" : "В избранное", systemImage: "heart") {
                                model.perform(.favorite(track.id))
                            }
                            Button("В плейлист", systemImage: "text.badge.plus") { model.present(.assign(track.id)) }
                            Button("Удалить", systemImage: "trash", role: .destructive) { model.present(.deleteTrack(track.id)) }
                        }
                        .id(index)
                    }
                }
            }
            .onChange(of: model.state.selection, initial: true) { old, value in
                withAnimation(reduced || old == value ? nil : KlangMotion.feedback) {
                    reader.scrollTo(value, anchor: .center)
                }
            }
        }
    }
}
#endif
