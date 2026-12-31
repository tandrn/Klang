#if os(iOS)
import SwiftUI

struct CatalogPage: View {
    let model: PrototypeModel
    let route: CatalogRoute
    @State private var creditURL: URL?
    @Environment(\.verticalSizeClass) private var vertical
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        switch route {
        case .listening(let list): ListeningPage(model: model, list: list)
        case .playlist(let id):
            PlaylistDetail(model: model, id: id)
        case .albums:
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 146), spacing: 16, alignment: .topLeading)], alignment: .leading, spacing: 22) {
                    ForEach(model.catalog.albums, id: \.id) { record in
                        albumTile(record)
                    }
                }.padding()
            }.navigationTitle("Альбомы")
            .overlay {
                if model.catalog.albums.isEmpty {
                    ContentUnavailableView("Нет альбомов", systemImage: "square.stack")
                }
            }
        case .artists:
            List(model.catalog.artists, id: \.self) { name in
                NavigationLink(value: CatalogRoute.artist(name)) {
                    HStack(spacing: 14) {
                        if let record = model.catalog.albums(for: name).first {
                            ArtistPortrait(model: model, name: name, fallback: record.cover)
                                .frame(width: 56, height: 56).clipShape(.circle)
                        }
                        Text(name).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .contextMenu {
                    LibraryPinButton(model: model, pin: .artist(LibraryPin.artistKey(name)))
                }
            }.listStyle(.plain).navigationTitle("Исполнители")
        case .album(let id):
            detail(.album(id, nil), artist: nil, cover: model.catalog.albums.first { $0.id == id }?.cover)
        case .artist(let name):
            detail(.artist(name), artist: name, cover: model.catalog.albums(for: name).first?.cover)
        }
    }

    private func albumTile(_ album: AlbumIndex.Album) -> some View {
        Button { model.navigate(.album(album.id)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                CoverView(track: album.cover, root: model.library.root)
                Text(album.cover.albumTitle).font(.subheadline.weight(.semibold))
                Text(album.cover.credit).font(.footnote).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("albumTile")
        .contextMenu { LibraryPinButton(model: model, pin: .album(album.id)) }
    }

    @ViewBuilder private func detail(_ source: CollectionFilter, artist: String?, cover: Track?) -> some View {
        let songs = source.songs(in: model.allTracks, settings: model.settings)
        if let cover, !songs.isEmpty {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    hero(cover, source: source, artist: artist, songs: songs)
                    if let artist {
                        Text("Альбомы").font(.title2.bold()).padding(.horizontal, 20)
                        let albums = model.catalog.albums(for: artist)
                        if albums.count == 1, let record = albums.first {
                            Button { model.navigate(.album(record.id)) } label: {
                                HStack(spacing: 12) {
                                    CoverView(track: record.cover, root: model.library.root, small: true)
                                        .frame(width: 64, height: 64)
                                    Text(record.cover.albumTitle).font(.headline)
                                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    Spacer()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }.contentShape(Rectangle())
                            }.buttonStyle(.plain).padding(.horizontal, 20).padding(.vertical, 10)
                        } else {
                            ScrollView(.horizontal) {
                                LazyHStack(alignment: .top, spacing: 14) {
                                    ForEach(albums, id: \.id) { record in
                                        albumTile(record).frame(width: 142)
                                    }
                                }.padding(.horizontal, 20)
                            }.scrollIndicators(.hidden).padding(.vertical, 12)
                        }
                        Text("Песни").font(.title2.bold()).padding(.horizontal, 20).padding(.vertical, 8)
                    }
                    ForEach(songs.enumerated(), id: \.element.id) { index, song in
                        if artist == nil, let disc = song.discNumber,
                           (index == 0 || songs[index - 1].discNumber != disc),
                           songs.first?.discNumber != songs.last?.discNumber {
                            Text("Диск \(disc)").font(.headline).padding(.horizontal, 20).padding(.vertical, 10)
                        }
                        CatalogSongRow(model: model, source: source, song: song, index: index, artwork: artist != nil)
                    }
                }
            }

            .navigationBarTitleDisplayMode(.inline)
            .task(id: model.avatarRevision + model.photoRevision) {
                if let artist { creditURL = await model.library.portraitCredit(artist) }
            }
            .toolbar {
                if artist != nil, let creditURL {
                    ToolbarItem(placement: .topBarTrailing) {
                        Link(destination: creditURL) {
                            Label("Автор и лицензия фото", systemImage: "info.circle")
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    if let pin = LibraryPin(source) {
                        LibraryPinButton(model: model, pin: pin).labelStyle(.iconOnly)
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Настройки", systemImage: "gearshape") { model.present(.more) }
                }
            }
        } else {
            ContentUnavailableView("Нет песен", systemImage: "music.note")
        }
    }

    private func hero(_ cover: Track, source: CollectionFilter, artist: String?, songs: [Track]) -> some View {
        let horizontal = vertical == .compact
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 18))
        let seconds = Int(songs.reduce(0) { $0 + $1.duration })
        return layout {
            Group {
                if let artist {
                    PortraitPicker(model: model, name: artist, fallback: cover)
                } else {
                    CoverView(track: cover, root: model.library.root)
                }
            }
                .clipShape(.rect(cornerRadius: artist == nil ? 12 : 160))
                .frame(maxWidth: horizontal ? 200 : artist == nil ? 254 : 190)
                .shadow(color: .black.opacity(0.18), radius: 14, y: 7)
            VStack(spacing: 7) {
                Text(artist ?? cover.albumTitle)
                    .font(.title.bold()).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(artist == nil ? "albumHeading" : "artistHeading")
                if artist == nil {
                    Button { model.navigate(.artist(cover.credit)) } label: {
                        HStack(spacing: 5) {
                            Text(cover.credit).fixedSize(horizontal: false, vertical: true)
                            Image(systemName: "chevron.right").font(.caption.bold())
                        }.font(.title3).frame(minHeight: 44)
                    }.accessibilityIdentifier("albumArtist")
                }
                Text("Треков: \(songs.count)  ·  \(seconds / 60) мин \(seconds % 60) с")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    Button { model.playCollection(source, shuffle: false) } label: {
                        Label("Слушать", systemImage: "play.fill").frame(maxWidth: .infinity, minHeight: 32)
                    }.accessibilityIdentifier("playCollection")
                    Button { model.playCollection(source, shuffle: true) } label: {
                        Label("Вразброс", systemImage: "shuffle").frame(maxWidth: .infinity, minHeight: 32)
                    }.accessibilityIdentifier("mixCollection")
                }.font(.subheadline.bold()).buttonStyle(.glass).padding(.top, 10)
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8).padding(.bottom, 24)
        .frame(maxWidth: .infinity)
        .background {
            if !opaque, let image = cover.artwork(in: model.library.root, small: true) {
                ArtworkWash(image: image, saturation: model.settings.albumColors == true ? 1 : 0, zoom: 1.15)
                    .opacity(0.22)
                    .mask(LinearGradient(colors: [.clear, .black, .clear], startPoint: .top, endPoint: .bottom))
                .accessibilityHidden(true)
            }
        }
    }
}
#endif
