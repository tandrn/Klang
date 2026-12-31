#if os(iOS)
import Foundation

enum LibraryPin: Hashable, Codable, Identifiable {
    case album(AlbumID), artist(String), playlist(UUID)

    var id: Self { self }

    init?(_ source: CollectionFilter) {
        switch source {
        case .album(let id, _): self = .album(id)
        case .artist(let name): self = .artist(Self.artistKey(name))
        case .playlist(let id): self = .playlist(id)
        default: return nil
        }
    }

    static func artistKey(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
    }

    var source: CollectionFilter {
        switch self {
        case .album(let id): .album(id, nil)
        case .artist(let name): .artist(name)
        case .playlist(let id): .playlist(id)
        }
    }

    var route: CatalogRoute {
        switch self {
        case .album(let id): .album(id)
        case .artist(let name): .artist(name)
        case .playlist(let id): .playlist(id)
        }
    }

    var icon: String {
        switch self {
        case .album: "square.stack"
        case .artist: "music.mic"
        case .playlist: "music.note.list"
        }
    }

    var kind: String {
        switch self {
        case .album: "Альбом"
        case .artist: "Исполнитель"
        case .playlist: "Плейлист"
        }
    }
}
#endif
