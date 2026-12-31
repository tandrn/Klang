#if os(iOS)
import SwiftUI

struct ModernQueue: View {
    let model: PrototypeModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @State private var adding = false
    @State private var query = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let song = model.playback.current {
                    nowPlaying(song)
                        .padding(12)
                        .glassEffect(.regular, in: .rect(cornerRadius: 26))
                        .padding(.horizontal, 14).padding(.vertical, 10)
                }
                upcoming
            }
            .navigationTitle("Очередь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Сохранить в плейлист", systemImage: "text.badge.plus") { model.beginQueuePlaylist() }
                        .accessibilityIdentifier("saveQueuePlaylist")
                        .disabled(model.queuePlaylistSongs.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть", systemImage: "xmark") { model.present(nil) }
                }
            }
            .navigationDestination(isPresented: $adding) {
                List(LibrarySearch(query).songs(model.allTracks).filter { $0.id != model.playback.current?.id }) { song in
                    Button {
                        model.perform(.playNext(song.id))
                        adding = false
                    } label: {
                        songLabel(song)
                    }.buttonStyle(.plain).accessibilityIdentifier("queueCandidate")
                }
                .listStyle(.plain)
                .navigationTitle("Играть следующей")
                .searchable(text: $query, prompt: "Песня, артист или альбом")
            }
        }
        .presentationBackground {
            ZStack {
                Color(uiColor: .systemGroupedBackground)
                if !opaque, let song = model.playback.current,
                   let image = song.artwork(in: model.library.root, small: true) {
                    ArtworkWash(image: image, saturation: model.settings.albumColors == true ? 1.2 : 0, zoom: 1.25)
                        .opacity(0.23)
                        .id(song.id).transition(.opacity)
                }
            }.clipped().animation(reduced ? KlangMotion.fade : KlangMotion.panel, value: model.playback.current?.id)
        }
        .presentationDetents(detents)
        .animation(reduced ? nil : KlangMotion.panel, value: detents)
        .presentationDragIndicator(.visible)
    }

    private var detents: Set<PresentationDetent> {
        let count = model.upcoming.count
        guard !adding, !textSize.isAccessibilitySize, count <= 6 else { return [.large] }
        let rows = max(2, count)
        return [.height(274 + CGFloat(rows) * 64), .large]
    }

    private func nowPlaying(_ song: Track) -> some View {
        HStack(spacing: 12) {
            CoverView(track: song, root: model.library.root, small: true)
                .frame(width: 68, height: 68)
                .id(song.id).transition(.opacity)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    PlayingIndicator(playing: model.playback.playing).accessibilityHidden(true)
                    Text(model.playback.playing ? "Сейчас играет" : "На паузе")
                }
                    .font(.caption).foregroundStyle(.secondary)
                MarqueeText(song.title).font(.headline).accessibilityIdentifier("queueCurrent")
                MarqueeText(song.artist).font(.subheadline).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, alignment: .leading)
                .id(song.id).transition(.opacity)
            Button { model.apply(.playPause) } label: {
                Image(systemName: model.playback.playing ? "pause.fill" : "play.fill")
                    .contentTransition(.symbolEffect(.replace)).frame(width: 32, height: 32)
            }.buttonStyle(.plain).frame(width: 44, height: 44)
                .accessibilityLabel(model.playback.playing ? "Пауза" : "Воспроизвести")
        }
        .animation(reduced ? nil : .smooth(duration: 0.26), value: song.id)
        .animation(reduced ? nil : .smooth(duration: 0.2), value: model.playback.playing)
    }

    private var upcoming: some View {
        let ids = model.upcoming
        let total = ids.reduce(0.0) { $0 + (model.lookup[$1]?.duration ?? 0) }
        return VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 0) {
                        Text("Далее").font(.headline)
                        Text(" \(ids.count)").foregroundStyle(.secondary).contentTransition(.numericText())
                    }
                    TimelineView(.periodic(from: .now, by: model.playback.playing ? 1 : 3600)) { _ in
                        let seconds = Int(max(0, model.playback.duration - model.playback.elapsed) + total)
                        Text(Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)))
                            .monospacedDigit().font(.caption).foregroundStyle(.secondary)
                            .accessibilityLabel("Осталось \(seconds) секунд")
                    }
                }
                Spacer()
                HStack(spacing: 0) {
                    SleepControl(model: model)
                    Button { model.perform(.shuffle) } label: {
                        Image(systemName: "shuffle").frame(width: 44, height: 44)
                            .background(.primary.opacity(model.settings.shuffle ? 0.12 : 0), in: .circle)
                    }.accessibilityLabel("Перемешать").accessibilityValue(model.settings.shuffle ? "Вкл." : "Выкл.")
                    Button { model.perform(.loop) } label: {
                        Image(systemName: model.settings.loop == .one ? "repeat.1" : "repeat")
                            .contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44)
                            .background(.primary.opacity(model.settings.loop == .off ? 0 : 0.12), in: .circle)
                    }.accessibilityLabel("Повтор").accessibilityValue(model.settings.loop.rawValue)
                    Button {
                        query = ""
                        adding = true
                    } label: {
                        Image(systemName: "plus").frame(width: 44, height: 44)
                    }.accessibilityLabel("Играть следующей").accessibilityIdentifier("queueAdd")
                        .disabled(model.allTracks.count < 2)
                }.padding(3).glassEffect(.regular, in: .capsule)
            }
            .buttonStyle(.plain).padding(.leading, 18).padding(.trailing, 14).padding(.vertical, 6)
            .animation(reduced ? nil : .smooth(duration: 0.22), value: model.settings.loop)
            .animation(reduced ? nil : .smooth(duration: 0.22), value: model.settings.shuffle)
            if ids.isEmpty {
                ContentUnavailableView("Очередь пуста", systemImage: "music.note.list")
            } else {
                List {
                    ForEach(ids, id: \.self) { id in
                        if let song = model.lookup[id] {
                            Button { model.startQueued(song) } label: {
                                songLabel(song)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowInsets(.init(top: 7, leading: 18, bottom: 7, trailing: 12))
                            .contextMenu {
                                Button("Играть следующей", systemImage: "text.insert") { model.perform(.playNext(id)) }
                            }
                        }
                    }
                    .onMove { offsets, destination in
                        guard let from = offsets.first, ids == model.upcoming else { return }
                        model.moveQueued(from: from, to: destination > from ? destination - 1 : destination)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .environment(\.editMode, .constant(.active))
            }
        }
        .animation(reduced ? nil : KlangMotion.content, value: ids.count)
        .animation(KlangMotion.fade, value: ids.isEmpty)
    }

    private func songLabel(_ song: Track) -> some View {
        HStack(spacing: 12) {
            CoverView(track: song, root: model.library.root, small: true).frame(width: 46, height: 46)
            VStack(alignment: .leading, spacing: 3) {
                Text(song.title).font(.body.weight(.medium))
                Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
            }.multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(String(format: "%d:%02d", Int(song.duration) / 60, Int(song.duration) % 60))
                .font(.caption).monospacedDigit().foregroundStyle(.secondary).fixedSize()
        }.contentShape(Rectangle())
    }
}
#endif
