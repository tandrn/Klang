#if os(iOS)
import Foundation

struct LibrarySettings: Codable {
    struct Playlist: Codable, Identifiable {
        var id = UUID()
        var name: String
        var songs: [String] = []
    }

    enum Loop: String, Codable {
        case off = "Выкл."
        case all = "Все"
        case one = "Один"
        var next: Self { self == .off ? .all : self == .all ? .one : .off }
    }

    var favorites: Set<String> = []
    var lists: [Playlist] = []
    var shuffle = false
    var loop = Loop.off

    mutating func remove(_ id: String) {
        favorites.remove(id)
        for i in lists.indices { lists[i].songs.removeAll { $0 == id } }
    }

    static func read(from root: URL) throws -> Self {
        let url = root.appending(path: ".settings.json")
        guard FileManager.default.fileExists(atPath: url.path) else { return Self() }
        return try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
    }

    func write(to root: URL) throws {
        try JSONEncoder().encode(self).write(to: root.appending(path: ".settings.json"), options: .atomic)
    }
}

enum CollectionFilter: Equatable {
    case album(AlbumID, String?)
    case all, favorites, playlist(UUID), search(String)

    var isSearch: Bool { if case .search = self { return true }; return false }

    func songs(in tracks: [Track], settings: LibrarySettings) -> [Track] {
        switch self {
        case .album(let id, _): return tracks.filter { AlbumID($0) == id }.sorted(by: Track.albumOrder)
        case .all: return tracks
        case .favorites: return tracks.filter { settings.favorites.contains($0.id) }
        case .playlist(let id):
            let lookup = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
            return settings.lists.first { $0.id == id }?.songs.compactMap { lookup[$0] } ?? []
        case .search(let query):
            let words = query.split(whereSeparator: \.isWhitespace)
            return tracks.filter { track in
                let text = [track.title, track.artist, track.album].joined(separator: " ")
                return words.allSatisfy { text.localizedStandardContains(String($0)) }
            }
        }
    }
}

struct PlayQueue {
    var source = CollectionFilter.all
    var order: [String] = []

    mutating func rebuild(_ tracks: [Track], current: String?, shuffle: Bool) {
        order = tracks.map(\.id)
        if shuffle {
            order.shuffle()
            if let current, let index = order.firstIndex(of: current) { order.swapAt(0, index) }
        }
    }

    mutating func sync(_ tracks: [Track], shuffle: Bool) {
        let ids = tracks.map(\.id)
        guard shuffle else { order = ids; return }
        let existing = Set(order), valid = Set(ids)
        order.removeAll { !valid.contains($0) }
        order += ids.filter { !existing.contains($0) }.shuffled()
    }

    mutating func target(current: String?, step: Int, automatic: Bool, settings: LibrarySettings) -> String? {
        guard !order.isEmpty else { return nil }
        if automatic, settings.loop == .one { return current }
        guard let index = order.firstIndex(where: { $0 == current }) else {
            return step < 0 ? order.last : order.first
        }
        if automatic && index == order.count - 1 {
            guard settings.loop == .all else { return nil }
            if settings.shuffle {
                order.shuffle()
                if order.count > 1, order.first == current { order.swapAt(0, 1) }
            }
            return order.first
        }
        return order[(index + step + order.count) % order.count]
    }
}
#endif
