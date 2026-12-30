#if os(iOS)
import SwiftUI

enum LibraryTab: Hashable { case library, albums, favorites, playlists, search }
enum CatalogRoute: Hashable {
    case listening(SmartList?)
    case albums, artists, album(AlbumID), artist(String), playlist(UUID)
}

extension PrototypeModel {
    func shuffleFrom(_ source: CollectionFilter) {
        queue.source = source
        settings.shuffle = true
        queue.rebuild(source.songs(in: allTracks, settings: settings), current: playback.current?.id, shuffle: true)
        save()
    }

    var libraryTab: LibraryTab {
        if let catalogTab { return catalogTab }
        return switch filter {
        case .favorites: .favorites
        case .search: .search
        default: .library
        }
    }

    func navigate(_ route: CatalogRoute) {
        let tab = libraryTab
        var path = catalogPaths[tab] ?? []
        if let index = path.firstIndex(of: route) {
            path = Array(path.prefix(through: index))
        } else {
            path.append(route)
        }
        playerVisible = false
        withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .smooth(duration: 0.32)) {
            catalogPaths[tab] = path
        }
    }

    // Browsing keeps the library filter intact. Playback owns its own source.
    func playCollection(_ source: CollectionFilter, startingAt id: String? = nil, shuffle: Bool? = nil) {
        let songs = source.songs(in: allTracks, settings: settings)
        guard let song = id.flatMap({ lookup[$0] }) ?? (shuffle == true ? songs.randomElement() : songs.first),
              songs.contains(where: { $0.id == song.id }) else { return }
        if let shuffle, settings.shuffle != shuffle { perform(.shuffle) }
        queue.source = source
        queue.rebuild(songs, current: song.id, shuffle: settings.shuffle)
        startQueued(song)
        if case .album = source, id != nil { playerVisible = false }
        else if case .snapshot = source { playerVisible = false }
        else if case .playlist = source { playerVisible = false }
        else { showCurrent() }
    }
}
#endif
