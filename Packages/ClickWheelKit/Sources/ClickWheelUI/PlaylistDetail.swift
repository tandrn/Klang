#if os(iOS)
import SwiftUI
import PhotosUI

struct PlaylistDetail: View {
    let model: PrototypeModel
    let id: UUID
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var editing: EditMode = .inactive
    @State private var photo: PhotosPickerItem?
    @State private var choosing = false
    @State private var saving = false

    var body: some View {
        if let list = model.settings.lists.first(where: { $0.id == id }) {
            let songs = list.songs.compactMap { model.lookup[$0] }
            List {
                if !editing.isEditing {
                    VStack(spacing: 14) {
                        Button { choosing = true } label: {
                            PlaylistCover(model: model, list: list, small: false)
                                .frame(maxWidth: 216)
                                .overlay(alignment: .bottomTrailing) {
                                    Image(systemName: "camera.fill").font(.callout)
                                        .frame(width: 38, height: 38)
                                        .glassEffect(.regular, in: .circle).padding(9)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Выбрать обложку")
                        .disabled(saving)
                        Text(list.name).font(.title.bold()).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        if songs.isEmpty {
                            Button("Добавить песни") { model.present(.pick(id)) }.buttonStyle(.glass)
                        } else {
                            HStack(spacing: 10) {
                                Button { model.playCollection(.playlist(id), shuffle: false) } label: {
                                    Label("Слушать", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 32)
                                }
                                Button { model.playCollection(.playlist(id), shuffle: true) } label: {
                                    Label("Вразброс", systemImage: "shuffle").frame(maxWidth: .infinity, minHeight: 32)
                                }
                            }.font(.subheadline.bold()).buttonStyle(.glass)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.bottom, 8)
                    .listRowSeparator(.hidden)
                }
                ForEach(songs.enumerated(), id: \.element.id) { index, song in
                    Group {
                        if editing.isEditing {
                            HStack(spacing: 10) {
                                CoverView(track: song, root: model.library.root, small: true)
                                    .frame(width: 44, height: 44)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(song.title).font(.headline)
                                    Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                                }.fixedSize(horizontal: false, vertical: true)
                            }.padding(.vertical, 7).padding(.leading, 9)
                        } else {
                            CatalogSongRow(model: model, source: .playlist(id), song: song, index: index, artwork: true)
                        }
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.visible, edges: .bottom)
                    .swipeActions(allowsFullSwipe: false) {
                        Button("Убрать из плейлиста", systemImage: "minus.circle", role: .destructive) {
                            remove(song.id)
                        }
                    }
                    .accessibilityAction(named: "Убрать из плейлиста") { remove(song.id) }
                }
                .onMove { offsets, target in
                    model.changePlaylist(id) { $0.move(fromOffsets: offsets, toOffset: target) }
                }
                .onDelete { offsets in
                    model.changePlaylist(id) { $0.remove(atOffsets: offsets) }
                }
            }
            .listStyle(.plain)
            .environment(\.editMode, $editing)
            .navigationTitle(editing.isEditing ? list.name : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if editing.isEditing {
                    Button("Готово") { setEditing(false) }
                } else {
                    if !songs.isEmpty {
                        Button("Добавить песни", systemImage: "plus") { model.present(.pick(id)) }
                            .accessibilityIdentifier("addSongs")
                    }
                    Menu("Изменить плейлист", systemImage: "ellipsis") {
                        LibraryPinButton(model: model, pin: .playlist(id))
                        if !songs.isEmpty {
                            Button("Изменить порядок", systemImage: "arrow.up.arrow.down") { setEditing(true) }
                        }
                        Button("Выбрать обложку", systemImage: "photo") { choosing = true }
                        if list.coverKey != nil {
                            Button("Вернуть коллаж", systemImage: "square.grid.2x2") {
                                Task { await model.setPlaylistCover(nil, id: id) }
                            }
                        }
                        Button("Переименовать", systemImage: "pencil") { model.present(.edit(.rename(id))) }
                        Button("Удалить плейлист", systemImage: "trash", role: .destructive) {
                            model.present(.deleteList(id))
                        }
                    }.accessibilityIdentifier("playlistMenu")
                }
            }
            .photosPicker(isPresented: $choosing, selection: $photo, matching: .images)
            .task(id: photo) {
                guard let photo else { return }
                saving = true
                defer { saving = false; self.photo = nil }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    try Task.checkCancellation()
                    await model.setPlaylistCover(data, id: id)
                } catch {
                    if !Task.isCancelled { model.notice = "Не удалось открыть фотографию." }
                }
            }
        }
    }

    private func remove(_ song: String) {
        withAnimation(reduced ? nil : .smooth(duration: 0.25)) {
            model.changePlaylist(id) { $0.removeAll { $0 == song } }
        }
    }

    private func setEditing(_ active: Bool) {
        withAnimation(reduced ? nil : .smooth(duration: 0.28)) {
            editing = active ? .active : .inactive
        }
    }
}
#endif
