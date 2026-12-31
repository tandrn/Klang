#if os(iOS)
import SwiftUI

struct ModernLibrary: View {
    let model: PrototypeModel
    @FocusState private var searchFocused: Bool

    private var section: LibraryTab { model.libraryTab }

    var body: some View {
        TabView(selection: Binding(get: { section }, set: select)) {
            Tab("Медиатека", systemImage: "music.note.house", value: LibraryTab.library) {
                stack(.library)
                .modifier(TabSurface(model: model, tab: .library))
            }
            Tab("Альбомы", systemImage: "square.stack", value: LibraryTab.albums) {
                NavigationStack(path: path(.albums)) {
                    CatalogPage(model: model, route: .albums)
                        .navigationDestination(for: CatalogRoute.self) { CatalogPage(model: model, route: $0) }
                }
                .modifier(TabSurface(model: model, tab: .albums))
            }
            Tab("Избранное", systemImage: "heart", value: LibraryTab.favorites) {
                stack(.favorites)
                .modifier(TabSurface(model: model, tab: .favorites))
            }
            Tab("Плейлисты", systemImage: "music.note.list", value: LibraryTab.playlists) {
                NavigationStack(path: path(.playlists)) {
                    PlaylistShelf(model: model)
                        .navigationDestination(for: CatalogRoute.self) { CatalogPage(model: model, route: $0) }
                }
                .modifier(TabSurface(model: model, tab: .playlists))
            }
            Tab("Поиск", systemImage: "magnifyingglass", value: LibraryTab.search) {
                NavigationStack(path: path(.search)) {
                    songs.navigationDestination(for: CatalogRoute.self) { CatalogPage(model: model, route: $0) }
                        .searchable(text: Binding(get: {
                            if case .search(let query) = model.filter { return query }
                            return ""
                        }, set: { query in
                            if section == .search, !model.inPlayer, model.panel == nil, model.filter != .search(query) {
                                model.browse(.search(query))
                            }
                        }), placement: .navigationBarDrawer(displayMode: .always), prompt: "Песня, артист или альбом")
                        .searchFocused($searchFocused)
                }
                .modifier(TabSurface(model: model, tab: .search))
            }
        }
        .onChange(of: section) { searchFocused = false }
        .onChange(of: model.inPlayer) {
            if model.inPlayer { searchFocused = false }
        }
    }

    private func select(_ tab: LibraryTab) {
        switch tab {
        case .albums, .playlists: model.catalogTab = tab
        case .library: model.browse(.all)
        case .favorites: model.browse(.favorites)
        case .search: if section != .search { model.browse(.search("")) }
        }
    }

    private func path(_ tab: LibraryTab) -> Binding<[CatalogRoute]> {
        Binding(get: { model.catalogPaths[tab] ?? [] }, set: { model.catalogPaths[tab] = $0 })
    }

    private func stack(_ tab: LibraryTab) -> some View {
        NavigationStack(path: path(tab)) {
            songs.navigationDestination(for: CatalogRoute.self) { CatalogPage(model: model, route: $0) }
        }
    }

    private var songs: some View {
        List {
            if section == .library, model.filter == .all {
                PinnedCollectionsSection(model: model)
                if !model.tracks.isEmpty { LibrarySortBar(model: model) }
            }
            if case .search(let query) = model.filter {
                SearchDestinations(model: model, query: query)
            }
            ForEach(model.tracks.enumerated(), id: \.element.id) { index, song in
                HStack(spacing: 12) {
                    Button {
                        searchFocused = false
                        model.open(index)
                    } label: {
                        HStack(spacing: 12) {
                            SongThumbnail(model: model, song: song, side: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(song.title).font(.body.weight(.medium))
                                Text(song.artist).font(.subheadline).foregroundStyle(.secondary)
                            }.multilineTextAlignment(.leading).lineLimit(nil).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }.contentShape(Rectangle())
                    }.accessibilityIdentifier("song-\(index)")
                    Button { model.present(.track(song.id)) } label: {
                        Image(systemName: "ellipsis").frame(width: 44, height: 44)
                    }.accessibilityLabel("Действия с песней")
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets(top: 6, leading: 18, bottom: 6, trailing: 8))
                .swipeActions(allowsFullSwipe: false) {
                    Button("В плейлист", systemImage: "text.badge.plus") { model.present(.assign(song.id)) }
                        .tint(.gray)
                    if let current = model.playback.current, current.id != song.id {
                        Button("Следующей", systemImage: "text.insert") { model.perform(.playNext(song.id)) }
                            .tint(Color(white: 0.3))
                    }
                }
                .swipeActions(edge: .leading) {
                    let favorite = model.settings.favorites.contains(song.id)
                    Button(favorite ? "Убрать" : "В избранное", systemImage: favorite ? "heart.slash" : "heart") {
                        model.perform(.favorite(song.id))
                    }.tint(.gray)
                }
            }
        }
        .listStyle(.plain)
        // Keep the artist line clear of the mini player under the pinned search drawer.
        .safeAreaPadding(.bottom, section == .search && model.playback.current != nil && !model.miniHidden ? 32 : 0)
        .scrollDismissesKeyboard(.interactively)
        .overlay {
            if model.tracks.isEmpty && (section != .search || model.allTracks.isEmpty) {
                ContentUnavailableView {
                    Label(model.allTracks.isEmpty ? "Добавьте музыку" : section == .search ? "Ничего не найдено" : "Пока нет песен",
                          systemImage: section == .favorites ? "heart" : "music.note")
                } actions: {
                    if model.allTracks.isEmpty {
                        Button("Добавить из «Файлов»") { model.perform(.importFiles) }.buttonStyle(.glass)
                    } else if case .playlist(let id) = model.filter {
                        Button("Добавить песни") { model.present(.pick(id)) }.buttonStyle(.glass)
                    }
                }
            }
        }
        .navigationTitle(section == .search ? "Поиск" : model.collectionTitle)
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                if section == .library {
                    NavigationLink(value: CatalogRoute.listening(nil)) {
                        Label("История", systemImage: "clock.arrow.circlepath")
                    }.accessibilityIdentifier("history")
                }
                Button("Настройки", systemImage: "gearshape") { model.present(.more) }
                    .accessibilityIdentifier("modernSettings")
            }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if model.download.active {
                    Button { model.download.presented = true } label: {
                        ProgressView(value: model.download.importing ? nil : model.download.fraction)
                            .progressViewStyle(.circular)
                    }.accessibilityLabel("Ход загрузки")
                } else if model.importing { ProgressView() }
                else {
                    Menu("Импорт", systemImage: "plus") {
                        Button("Из «Файлов»", systemImage: "folder") { model.perform(.importFiles) }
                        Button("Автоимпорт", systemImage: "folder.badge.plus") { model.folder.presented = true }
                        Button("По ссылке", systemImage: "link") { model.download.presented = true }
                    }.accessibilityIdentifier("importMenu")
                }
            }
        }
    }
}

#endif
