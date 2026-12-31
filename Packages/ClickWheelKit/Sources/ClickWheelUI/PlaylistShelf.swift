#if os(iOS)
import SwiftUI

struct PlaylistCover: View {
    let model: PrototypeModel
    let list: LibrarySettings.Playlist
    var small = true

    @State private var custom: UIImage?
    @Environment(\.accessibilityReduceMotion) private var reduced

    private var images: [UIImage] {
        var seen = Set<AlbumID>()
        var result: [UIImage] = []
        for id in list.songs {
            guard let track = model.lookup[id], !seen.contains(AlbumID(track)),
                  let image = track.artwork(in: model.library.root, small: small) else { continue }
            seen.insert(AlbumID(track))
            result.append(image)
            if result.count == 4 { break }
        }
        return result
    }

    var body: some View {
        let covers = images
        Color.secondary.opacity(0.12).aspectRatio(1, contentMode: .fit)
            .overlay {
                if let custom, list.coverKey != nil {
                    Image(uiImage: custom).resizable().scaledToFill().id(ObjectIdentifier(custom)).transition(.opacity)
                } else if covers.isEmpty {
                    Image(systemName: "music.note.list").font(.title2).foregroundStyle(.secondary)
                } else {
                    VStack(spacing: 0) {
                        row(covers.prefix(covers.count == 3 ? 1 : min(2, covers.count)))
                        if covers.count > 2 { row(covers.suffix(2)) }
                    }
                }
            }
            .clipShape(.rect(cornerRadius: small ? 9 : 15))
            .accessibilityHidden(true)
            .task(id: list.coverKey) {
                guard let key = list.coverKey else { custom = nil; return }
                let data = await model.library.playlistImage(key, small: small)
                if !Task.isCancelled { custom = data.flatMap { UIImage(data: $0) } }
            }
            .animation(reduced ? nil : .easeInOut(duration: 0.22), value: custom.map(ObjectIdentifier.init))
            .animation(reduced ? nil : .easeInOut(duration: 0.22), value: list.songs)
    }

    private func row(_ images: ArraySlice<UIImage>) -> some View {
        HStack(spacing: 0) {
            ForEach(images.indices, id: \.self) { i in
                Color.clear.overlay { Image(uiImage: images[i]).resizable().scaledToFill() }.clipped()
            }
        }
    }
}

struct PlaylistLink: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let model: PrototypeModel
    let list: LibrarySettings.Playlist

    var body: some View {
        NavigationLink(value: CatalogRoute.playlist(list.id)) {
            HStack(spacing: 14) {
                PlaylistCover(model: model, list: list).frame(width: 68, height: 68)
                VStack(alignment: .leading, spacing: 5) {
                    Text(list.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                    let duration = list.songs.reduce(0.0) { $0 + (model.lookup[$1]?.duration ?? 0) }
                    Text(list.songs.isEmpty ? "Пустой плейлист" : "Треков: \(list.songs.count) · \(Int(duration) / 60) мин")
                        .font(.subheadline).foregroundStyle(.secondary)
                        .contentTransition(.numericText())
                        .animation(reduced ? nil : .smooth(duration: 0.22), value: list.songs.count)
                }
            }.padding(.vertical, 3)
        }.accessibilityIdentifier("playlistLink")
    }
}

struct PlaylistShelf: View {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let model: PrototypeModel
    var body: some View {
        List {
            Section("Умные плейлисты") {
                ForEach(SmartList.allCases, id: \.self) { list in
                    NavigationLink(value: CatalogRoute.listening(list)) {
                        HStack(spacing: 14) {
                            Image(systemName: list.icon).font(.title3)
                                .frame(width: 48, height: 48)
                                .background(.quaternary, in: .rect(cornerRadius: 11))
                            Text(list.rawValue).font(.headline)
                            Spacer()
                            Text(model.listening.songs(list, in: model.allTracks).count, format: .number)
                                .foregroundStyle(.secondary).contentTransition(.numericText())
                        }
                    }.accessibilityIdentifier("smart-\(list.icon)")
                }
            }
            Section("Мои плейлисты") {
                if model.settings.lists.isEmpty {
                    Button("Создать плейлист", systemImage: "plus") { model.present(.edit(.create(nil))) }
                }
                ForEach(model.settings.lists) { list in
                    PlaylistLink(model: model, list: list)
                        .contextMenu {
                            LibraryPinButton(model: model, pin: .playlist(list.id))
                            Button("Добавить песни", systemImage: "plus") { model.present(.pick(list.id)) }
                            Button("Переименовать", systemImage: "pencil") { model.present(.edit(.rename(list.id))) }
                            Button("Удалить плейлист", systemImage: "trash", role: .destructive) {
                                model.present(.deleteList(list.id))
                            }
                        }
                }
            }
        }
        .listStyle(.plain)
        .animation(reduced ? nil : .smooth(duration: 0.25), value: model.settings.lists.map(\.id))
        .navigationTitle("Плейлисты")
        .toolbar {
            Button("Создать плейлист", systemImage: "plus") { model.present(.edit(.create(nil))) }
        }
    }
}

#endif
