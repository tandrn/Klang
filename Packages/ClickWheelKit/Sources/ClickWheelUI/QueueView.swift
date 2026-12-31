#if os(iOS)
import SwiftUI

extension PrototypeModel {
    var upcoming: [String] {
        queue.upcoming(after: playback.current?.id, settings: settings)
    }

    func clampQueueSelection() {
        guard panel == .queue || panel == .nextSong else { return }
        cursor = min(cursor, max(0, panelCount - 1))
        if let movingSong, panel == .queue { self.movingSong = upcoming.contains(movingSong) ? movingSong : nil }
    }

    func moveQueued(from: Int, to: Int) {
        guard let current = playback.current?.id else { return }
        queue.move(from: from, to: to, current: current, settings: settings)
    }
}

struct QueueView: View {
    let model: PrototypeModel
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced

    var body: some View {
        let ids = model.upcoming
        VStack(spacing: 0) {
            if let current = model.playback.current {
                HStack(spacing: 10) {
                    Button { model.apply(.playPause) } label: {
                        Image(systemName: model.playback.playing ? "pause.fill" : "play.fill")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(model.playback.playing ? "Пауза" : "Воспроизвести")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(model.settings.loop == .one ? "Повтор песни" : model.playback.playing ? "Сейчас играет" : "На паузе")
                            .font(.caption).foregroundStyle(.secondary)
                        MarqueeText(current.title).font(.subheadline.bold())
                            .accessibilityIdentifier("queueCurrent")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button { model.apply(.next) } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Играть следующей")
                    .accessibilityIdentifier("queueAdd")
                    .disabled(model.allTracks.count < 2)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                Divider()
            }
            Button("Сохранить в плейлист", systemImage: "text.badge.plus") { model.beginQueuePlaylist() }
                .frame(maxWidth: .infinity, minHeight: 44)
                .buttonStyle(.plain)
                .accessibilityIdentifier("saveQueuePlaylist")
                .disabled(model.queuePlaylistSongs.isEmpty)
            Divider()
            if ids.isEmpty {
                Text(model.settings.loop == .all ? "Дальше повтор очереди" : "Очередь пуста")
                    .foregroundStyle(.secondary).frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    List {
                        ForEach(ids.enumerated(), id: \.element) { index, id in
                            if let song = model.lookup[id] {
                                row(song, selected: model.cursor == index)
                                    .id(id)
                            }
                        }
                        .onMove { offsets, destination in
                            guard let from = offsets.first, ids == model.upcoming else { return }
                            let to = destination > from ? destination - 1 : destination
                            model.moveQueued(from: from, to: to)
                            model.cursor = to
                            model.movingSong = nil
                        }
                    }
                    .listStyle(.plain)
                    .padding(.trailing, 10)
                    .scrollContentBackground(.hidden)
                    .environment(\.editMode, .constant(.active))
                    .animation(reduced ? KlangMotion.fade : KlangMotion.content, value: ids.count)
                    .onChange(of: model.cursor, initial: true) { old, value in
                        guard ids.indices.contains(value) else { return }
                        withAnimation(reduced || old == value ? nil : KlangMotion.feedback) {
                            reader.scrollTo(ids[value])
                        }
                    }
                    .onChange(of: ids.first) { _, first in
                        if model.cursor == 0, let first { reader.scrollTo(first, anchor: .top) }
                    }
                }
            }
        }
    }

    private func row(_ song: Track, selected: Bool) -> some View {
        Button {
            guard let index = model.upcoming.firstIndex(of: song.id) else { return }
            model.cursor = index
            model.apply(.select)
        } label: {
            HStack(spacing: 10) {
                CoverView(track: song, root: model.library.root, small: true)
                    .frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 1) {
                    MarqueeText(song.title, active: selected).font(.subheadline.weight(.medium))
                    MarqueeText(song.artist, active: selected).font(.caption).opacity(0.75)
                }
                Spacer(minLength: 0)
                if model.movingSong == song.id { Image(systemName: "arrow.up.arrow.down") }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(selected ? Color.white : .primary)
            .background(selected ? WheelPalette(scheme).accent : Color.clear, in: .rect(cornerRadius: 12))
            .contentShape(Rectangle())
            .animation(KlangMotion.fade, value: selected)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(song.title + " · " + song.artist)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button("Играть следующей", systemImage: "text.insert") { model.perform(.playNext(song.id)) }
        }
        .listRowInsets(.init(top: 2, leading: 8, bottom: 2, trailing: 8))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }
}
#endif
