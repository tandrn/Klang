#if os(iOS)
import Foundation

struct LibrarySettings: Codable {
    struct Playlist: Codable, Identifiable {
        var id = UUID()
        var name: String
        var songs: [String] = []
        var coverKey: UUID?
    }

    enum Loop: String, Codable {
        case off = "Выкл."
        case all = "Все"
        case one = "Один"
        var next: Self { self == .off ? .all : self == .all ? .one : .off }
    }

    var pins: [LibraryPin]?
    var lyricsOffsets: [String: Double]?
    var listening: Listening?
    var favorites: Set<String> = []
    var lists: [Playlist] = []
    var librarySort: LibrarySort?
    var randomOrder: [String]?
    var descending: Bool?
    var modern: Bool?
    var folder: FolderAccess?
    var onlinePortraits: Bool?
    var albumColors: Bool?
    var compactTitles: Bool?
    var shuffle = false
    var loop = Loop.off

    mutating func remove(_ id: String) {
        lyricsOffsets?[id] = nil
        listening?.entries[id] = nil
        randomOrder?.removeAll { $0 == id }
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

enum CollectionFilter: Equatable, Codable {
    case album(AlbumID, String?), artist(String)
    case snapshot([String])
    case all, favorites, playlist(UUID), search(String)

    var isSearch: Bool { if case .search = self { return true }; return false }

    func songs(in tracks: [Track], settings: LibrarySettings) -> [Track] {
        switch self {
        case .artist(let artist):
            return tracks.filter { $0.belongs(to: artist) }.sorted {
                let left = $0.albumTitle, right = $1.albumTitle
                return left == right ? Track.albumOrder($0, $1) : left.localizedStandardCompare(right) == .orderedAscending
            }
        case .album(let id, _): return tracks.filter { AlbumID($0) == id }.sorted(by: Track.albumOrder)
        case .all:
            guard settings.modern == true, let sort = settings.librarySort else { return tracks }
            return sort.ordered(tracks, descending: settings.descending == true, randomOrder: settings.randomOrder)
        case .favorites: return tracks.filter { settings.favorites.contains($0.id) }
        case .snapshot(let ids):
            let lookup = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
            return ids.compactMap { lookup[$0] }
        case .playlist(let id):
            let lookup = Dictionary(uniqueKeysWithValues: tracks.map { ($0.id, $0) })
            return settings.lists.first { $0.id == id }?.songs.compactMap { lookup[$0] } ?? []
        case .search(let query):
            return LibrarySearch(query).songs(tracks)
        }
    }
}

struct PlayQueue: Codable, Equatable {
    var source = CollectionFilter.all
    var order: [String] = []
    private var inserted = Set<String>()
    private var edited = false

    private func upcomingSlices(after current: String?, settings: LibrarySettings)
        -> (tail: ArraySlice<String>, wrapped: ArraySlice<String>) {
        guard let current, let index = order.firstIndex(of: current) else { return (order[...], []) }
        let wraps = settings.loop == .all && !settings.shuffle
        return (order.dropFirst(index + 1), wraps ? order.prefix(index) : [])
    }

    func upcomingCount(after current: String?, settings: LibrarySettings) -> Int {
        let slices = upcomingSlices(after: current, settings: settings)
        return slices.tail.count + slices.wrapped.count
    }

    func upcoming(after current: String?, settings: LibrarySettings) -> [String] {
        let slices = upcomingSlices(after: current, settings: settings)
        return Array(slices.tail) + slices.wrapped
    }

    mutating func playNext(_ id: String, after current: String) {
        guard current != id else { return }
        order.removeAll { $0 == id }
        if !order.contains(current) { order.insert(current, at: 0) }
        let index = order.firstIndex(of: current) ?? 0
        order.insert(id, at: index + 1)
        inserted.insert(id)
        edited = true
    }

    mutating func move(from: Int, to: Int, current: String, settings: LibrarySettings) {
        var ids = upcoming(after: current, settings: settings)
        guard ids.indices.contains(from), ids.indices.contains(to), from != to else { return }
        let item = ids.remove(at: from)
        ids.insert(item, at: to)
        if settings.loop == .all && !settings.shuffle {
            order = [current] + ids
        } else {
            order.replaceSubrange((order.count - ids.count)..<order.count, with: ids)
        }
        edited = true
    }

    mutating func changeShuffle(_ tracks: [Track], current: String?, shuffle: Bool) {
        let pending = order.dropFirst((order.firstIndex { $0 == current } ?? -1) + 1).filter { inserted.contains($0) }
        let active = current.flatMap { order.contains($0) ? $0 : nil }
        rebuild(tracks, current: current, shuffle: shuffle)
        if let active {
            if !order.contains(active) { order.insert(active, at: 0) }
            for id in pending.reversed() { playNext(id, after: active) }
        }
    }

    mutating func rebuild(_ tracks: [Track], current: String?, shuffle: Bool) {
        inserted.removeAll()
        edited = false
        order = tracks.map(\.id)
        if shuffle {
            order.shuffle()
            if let current, let index = order.firstIndex(of: current) { order.swapAt(0, index) }
        }
    }

    mutating func sync(_ tracks: [Track], library: [Track], current: String?, shuffle: Bool) {
        let ids = tracks.map(\.id)
        let available = Set(library.map(\.id))
        inserted.formIntersection(available)
        var valid = Set(ids).union(inserted)
        if let current, available.contains(current) { valid.insert(current) }
        if !edited && !shuffle && valid.count == ids.count { order = ids; return }
        order.removeAll { !valid.contains($0) }
        let existing = Set(order)
        let additions = ids.filter { !existing.contains($0) }
        order += shuffle ? additions.shuffled() : additions
    }

    // Manual skips wrap in both directions and never reshuffle the queue.
    func adjacent(to index: Int?, step: Int) -> String? {
        guard let index, order.indices.contains(index) else {
            return step < 0 ? order.last : order.first
        }
        return order[(index + step % order.count + order.count) % order.count]
    }

    mutating func target(current: String?, step: Int, automatic: Bool, settings: LibrarySettings) -> String? {
        guard !order.isEmpty else { return nil }
        if automatic, settings.loop == .one { return current }
        let index = order.firstIndex { $0 == current }
        if automatic && index == order.count - 1 {
            guard settings.loop == .all else { return nil }
            if settings.shuffle {
                order.shuffle()
                if order.count > 1, order.first == current { order.swapAt(0, 1) }
            }
            return order.first
        }
        return adjacent(to: index, step: step)
    }
}
#endif
