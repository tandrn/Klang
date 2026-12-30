#if os(iOS)
import SwiftUI

struct SearchDestinations: View {
    let model: PrototypeModel
    let query: String

    var body: some View {
        let search = LibrarySearch(query)
        if search.phrase.isEmpty {
            if !model.allTracks.isEmpty {
                Section("Разделы") {
                    Button("Альбомы", systemImage: "square.stack") { model.navigate(.albums) }
                    Button("Исполнители", systemImage: "music.mic") { model.navigate(.artists) }
                    Button("Плейлисты", systemImage: "music.note.square.stack") { model.catalogTab = .playlists }
                }
            }
        } else {
            let artists = model.catalog.artists.filter(search.matches)
            let albums = model.catalog.albums.filter { search.matches($0.cover.albumTitle + " " + $0.cover.credit) }
            let lists = model.settings.lists.filter { search.matches($0.name) }
            if !artists.isEmpty || !albums.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(artists, id: \.self) { artist in
                            Button { model.navigate(.artist(artist)) } label: {
                                HStack {
                                    ArtistPortrait(model: model, name: artist, fallback: nil)
                                        .frame(width: 50, height: 50)
                                    VStack(alignment: .leading) {
                                        MarqueeText(artist).font(.subheadline.bold())
                                        Text("Исполнитель").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }.frame(maxWidth: 240).accessibilityLabel(artist)
                        }
                        ForEach(albums, id: \.id) { album in
                            Button { model.navigate(.album(album.id)) } label: {
                                HStack {
                                    CoverView(track: album.cover, root: model.library.root, small: true)
                                        .frame(width: 50, height: 50)
                                    VStack(alignment: .leading) {
                                        MarqueeText(album.cover.albumTitle).font(.subheadline.bold())
                                        MarqueeText("Альбом · " + album.cover.credit).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }.frame(maxWidth: 260).accessibilityIdentifier("searchAlbum")
                        }
                    }
                    .buttonStyle(.plain)
                    .lineLimit(1)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 6)
                }.scrollIndicators(.hidden)
            }
            if !lists.isEmpty {
                Section("Плейлисты") {
                    ForEach(lists) { list in
                        PlaylistLink(model: model, list: list)
                    }
                }
            }
            if model.tracks.isEmpty && lists.isEmpty && artists.isEmpty && albums.isEmpty {
                ContentUnavailableView.search(text: query).listRowSeparator(.hidden)
            }
        }
        if !model.tracks.isEmpty {
            Text("Песни").font(.headline).foregroundStyle(.secondary).listRowSeparator(.hidden)
        }
    }
}
#endif
