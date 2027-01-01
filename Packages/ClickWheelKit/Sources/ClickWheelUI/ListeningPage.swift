#if os(iOS)
import SwiftUI

struct ListeningPage: View {
    let model: PrototypeModel
    let list: SmartList?
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var clearing = false

    var body: some View {
        let songs = model.listening.songs(list, in: model.allTracks)
        let ids = songs.map(\.id)
        let source = CollectionFilter.snapshot(ids)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if songs.isEmpty {
                    ContentUnavailableView(list == nil ? "История пуста" : "Пока нет песен",
                                           systemImage: list?.icon ?? "clock",
                                           description: Text(list?.rule ?? "Песня появится здесь, когда вы прослушаете 75% трека."))
                        .padding(.top, 70)
                } else {
                    if let list {
                        Text(list.rule).font(.subheadline).foregroundStyle(.secondary)
                            .padding(.horizontal).padding(.bottom)
                        HStack {
                            Button { model.playCollection(source, shuffle: false) } label: {
                                Label("Слушать", systemImage: "play.fill").frame(maxWidth: .infinity)
                            }
                            Button { model.playCollection(source, shuffle: true) } label: {
                                Label("Вразброс", systemImage: "shuffle").frame(maxWidth: .infinity)
                            }
                        }.buttonStyle(.glass).controlSize(.large).padding(.horizontal).padding(.bottom)
                    }
                    ForEach(Array(songs.enumerated()), id: \.element.id) { index, song in
                        VStack(alignment: .leading, spacing: 0) {
                            if list == nil, let entry = model.listening.entries[song.id] {
                                HStack {
                                    Text(verbatim: entry.last.formatted(.dateTime.day().month().hour().minute().locale(Locale(identifier: "ru_RU"))))
                                    Text("·  Прослушиваний \(entry.count)")
                                }.font(.caption).foregroundStyle(.secondary).padding(.leading, 78).padding(.top, 10)
                            }
                            CatalogSongRow(model: model, source: source, song: song, index: index, artwork: true)
                        }.transition(.opacity)
                    }
                }
            }.animation(reduced ? KlangMotion.fade : KlangMotion.content, value: ids)
        }

        .navigationTitle(list?.rawValue ?? "История")
        .navigationBarTitleDisplayMode(list == nil ? .large : .inline)
        .toolbar {
            if list == nil && !songs.isEmpty {
                Button("Очистить историю", systemImage: "trash") { clearing = true }
                    .confirmationDialog("Очистить историю?", isPresented: $clearing, titleVisibility: .visible) {
                        Button("Очистить историю", role: .destructive) {
                            #if KLANG_DEVICE_AUDIO
                            Task { await model.clearDeviceHistory() }
                            #else
                            model.settings.listening = nil
                            model.save()
                            #endif
                        }
                    } message: {
                        Text("Счётчики прослушиваний обнулятся. Песни останутся в медиатеке.")
                    }
            }
        }
    }
}
#endif
